//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveFHIRMockPatients
import GroveFoundation
import GroveHealthKit
import GroveViews
import struct ModelsR4.QuestionnaireResponse
import PlainlyShared
import SwiftUI


struct StudyHomeView: View {
    private let preloadedStudy: InProgressStudy?
    
    @LocalPreference(.resourceLimit) private var resourceLimit
    @Environment(PlainlyStandard.self) private var standard
    @Environment(HealthKit.self) private var healthKit
    @Environment(FHIRInterpretationModule.self) private var fhirInterpretationModule
    @Environment(FirebaseUpload.self) private var uploader: FirebaseUpload?
    @Environment(PendingReportStore.self) private var pendingReports: PendingReportStore?
    @Environment(Screening.self) private var screening
    @Environment(\.readableColumnWidth) private var readableColumnWidth
    @WaitingState private var waitingState
    
    @State private var isPresentingQuestionnaire = false
    // A UI test can open the chat without answering a study's questionnaire first.
    @State private var questionnaireResponse: QuestionnaireResponse? = FeatureFlags.skipInitialQuestionnaire
        ? QuestionnaireResponse(status: .init(.completed))
        : nil
    
    @State private var isPresentingEarliestHealthRecords = false
    @State private var isPresentingQRCodeScanner = false
    
    @State private var isPresentingStudyChatView = false
    // periphery:ignore - read and written by PageActions through its binding, which Periphery does not follow
    @State private var primaryActionState: ViewState = .idle
    /// What the intake questionnaire decided, when it stopped the study; ``Screening`` keeps it from then on.
    @State private var screeningOutcome: ScreeningOutcome?
    private let sessionStartTime = Date.now
    
    var body: some View {
        NavigationStack {
            studyContent
        }
    }

    private var studyContent: some View {
        observedContent
    }

    private var navigationContent: some View {
        mainContent
            .background(Color(.systemBackground))
            .navigationTitle("USER_STUDY_WECOME")
            .navigationBarTitleDisplayMode(.inline)
            #if targetEnvironment(simulator)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    SettingsButton()
                }
            }
            #endif
    }

    private var presentationContent: some View {
        navigationContent
            .sheet(isPresented: $isPresentingEarliestHealthRecords) {
                EarliestHealthRecordsView(dataSource: earliestDates)
                    .presentationDetents([.medium, .large])
            }
            .qrCodeScanningSheet(isPresented: $isPresentingQRCodeScanner) { payload in
                processStudyQRCode(payload)
            }
            .fullScreenCover(isPresented: $isPresentingQuestionnaire) {
                questionnaireSheetContent
            }
            .fullScreenCover(isPresented: $isPresentingStudyChatView) {
                chatSheetContent
            }
            .onChange(of: isPresentingStudyChatView) { _, isPresenting in
                guard !isPresenting else {
                    return
                }
                pendingReports?.retryPendingUploads()
            }
            .onChange(of: screeningOutcome) { _, outcome in
                guard let outcome, outcome.stopsTheStudy else {
                    return
                }
                Task {
                    await stopStudy(with: outcome)
                }
            }
    }

    private var observedContent: some View {
        presentationContent
            .task {
                await prepareInitialStudyState()
            }
            .task(id: fhirInterpretationModule.currentStudy?.study.id) {
                await preloadInitialQuestionnaire()
            }
    }

    @ViewBuilder private var questionnaireSheetContent: some View {
        if let currentStudy = fhirInterpretationModule.currentStudy {
            IntakeQuestionnaireSheet(
                inProgressStudy: currentStudy,
                response: $questionnaireResponse,
                screeningOutcome: $screeningOutcome
            )
        } else {
            ContentUnavailableView("Study not selected", systemImage: "document.badge.gearshape")
                .onAppear {
                    AppDiagnostics.questionnaire.fault(
                        "Questionnaire presentation requested without a selected study"
                    )
                }
        }
    }

    @ViewBuilder private var chatSheetContent: some View {
        if let currentStudy = fhirInterpretationModule.currentStudy {
            StudyChatView(model: .init(
                inProgressStudy: currentStudy,
                initialQuestionnaireResponse: questionnaireResponse,
                interpretationModule: fhirInterpretationModule,
                uploader: uploader,
                pendingReports: pendingReports
            ))
        } else {
            ContentUnavailableView("Study not selected", systemImage: "document.badge.gearshape")
                .onAppear {
                    AppDiagnostics.chat.fault(
                        "Chat presentation requested without a selected study"
                    )
                }
        }
    }


    @ViewBuilder private var mainContent: some View {
        if let stoppedOutcome {
            ScreeningStopView(outcome: stoppedOutcome, urgentCare: fhirInterpretationModule.currentStudy?.study.urgentCare)
        } else {
            GeometryReader { viewport in
                ScrollView {
                    VStack {
                        Spacer()
                        studyLogo
                        studyInformation
                        Spacer()
                        pendingReportsView
                            .padding(.horizontal, 32)
                        recordsStartDateView
                    }
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            // The same floating action the onboarding and the questionnaire end in, so it sits where theirs do.
            .floatingActions {
                primaryAction
                    .frame(maxWidth: readableColumnWidth)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    /// The outcome that keeps the study from going on, once screening has recorded one.
    /// The decision on record, or the one just made when recording it failed: a stop holds either way.
    private var stoppedOutcome: ScreeningOutcome? {
        guard let study = fhirInterpretationModule.currentStudy?.study,
              let outcome = screening.decision(for: study.id)?.outcome ?? screeningOutcome,
              outcome.stopsTheStudy else {
            return nil
        }
        return outcome
    }

    private var studyLogo: some View {
        Image("StanfordBlockSTree")
            .resizable()
            .scaledToFill()
            .frame(width: 100, height: 100)
            .accessibilityLabel(Text("Stanford Logo"))
    }

    private var studyInformation: some View {
        VStack(spacing: 24) {
            studyTitle
            studyDescription
        }
        .frame(maxWidth: readableColumnWidth)
        .padding(.top, 48)
    }

    private var studyTitle: some View {
        VStack(spacing: 8) {
            Text(fhirInterpretationModule.currentStudy?.study.title ?? "Plainly")
                .font(.title)
                .fontWeight(.bold)
                .foregroundColor(.primary)
        }
    }

    private var studyDescription: some View {
        let text: LocalizedStringResource = (fhirInterpretationModule.currentStudy?.study.explainer)
            .map { "\($0)" } ?? "Scan a QR Code to Participate in a Study"
        return Text(text)
            .font(.body)
            .multilineTextAlignment(.center)
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 32)
    }

    @ViewBuilder private var recordsStartDateView: some View {
        if let oldestHealthRecordTimestamp {
            Button {
                isPresentingEarliestHealthRecords = true
            } label: {
                Text("HEALTH_RECORDS_SINCE: \(oldestHealthRecordTimestamp, format: .plainlyOldestHealthSample)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fontWeight(.medium)
                    .underline()
            }
            .opacity(waitingState.isWaiting ? 0 : 1)
            .padding(.bottom, 16)
        }
    }

    @ViewBuilder private var pendingReportsView: some View {
        if let pendingReports, pendingReports.pendingCount > 0 {
            PendingReportsView(count: pendingReports.pendingCount, isUploading: pendingReports.isUploading) {
                pendingReports.retryPendingUploads()
            }
        }
    }

    private var primaryAction: some View {
        PageActions(viewState: $primaryActionState) {
            primaryActionTitle
        } action: {
            do {
                try await waitingState.run { @MainActor in
                    try await performPrimaryAction()
                }
            } catch {
                AppDiagnostics.study.logError(error, context: "Primary action")
                throw error
            }
        }
        .disabled(waitingState.isWaiting)
    }

    private var primaryActionTitle: Text {
        if waitingState.isWaiting {
            Text("LOADING_HEALTH_RECORDS")
        } else if fhirInterpretationModule.currentStudy == nil {
            Text("Scan QR Code")
        } else if isMissingPreChatQuestionnaire {
            Text("Start Questionnaire")
        } else {
            Text("START_SESSION")
        }
    }

    private func performPrimaryAction() async throws {
        guard fhirInterpretationModule.currentStudy != nil else {
            isPresentingQRCodeScanner = true
            return
        }
        if isMissingPreChatQuestionnaire {
            isPresentingQuestionnaire = true
            return
        }
        // the HealthKit permissions should already have been granted via the onboarding, but we re-request them here, just in case,
        // to make sure everything is in a proper state when the study gets launched.
        do {
            try await healthKit.askForAuthorization()
        } catch {
            AppDiagnostics.healthRecords.logError(error, context: "Refreshing Health Records authorization before chat")
            throw error
        }
        await fhirInterpretationModule.updateSchemas()
        isPresentingStudyChatView = true
    }
}


extension StudyHomeView {
    private var earliestDates: [String: Date] {
        fhirInterpretationModule.multipleResourceInterpreter.fhirStore.earliestDates(limit: resourceLimit)
    }

    private var oldestHealthRecordTimestamp: Date? {
        earliestDates.values.min()
    }

    /// Whether the currently enabled study has an initial questionnaire, and the user still needs to fill that out.
    private var isMissingPreChatQuestionnaire: Bool {
        fhirInterpretationModule.currentStudy?.study.hasInitialQuestionnaire == true && questionnaireResponse == nil
    }

    init(study: Study, userInfo: [String: String]) {
        preloadedStudy = Self.inProgress(study, userInfo: userInfo)
    }
    
    init() {
        preloadedStudy = nil
    }

    /// A study as it runs here: with its previews on a development deployment, however it was chosen.
    private static func inProgress(_ study: Study, userInfo: [String: String]) -> InProgressStudy {
        InProgressStudy(study: Deployment.isDevelopment ? study.enablingPreviews() : study, userInfo: userInfo)
    }

    @MainActor
    private func processStudyQRCode(_ payload: String) -> QRCodeScanningResponse {
        guard fhirInterpretationModule.currentStudy == nil else {
            return .stopScanning
        }
        do {
            let scanResult = try StudyQRCodeHandler.processQRCode(payload: payload)
            isPresentingQRCodeScanner = false
            fhirInterpretationModule.currentStudy = Self.inProgress(scanResult.study, userInfo: scanResult.userInfo)
            return .stopScanning
        } catch {
            AppDiagnostics.study.logError(error, context: "Selecting study from QR code")
            return .rejected(reason: error.reason)
        }
    }

    @MainActor
    private func prepareInitialStudyState() async {
        if let preloadedStudy {
            fhirInterpretationModule.currentStudy = preloadedStudy
        }
        if FeatureFlags.usesSampleHealthRecords {
            do {
                try await fhirInterpretationModule.multipleResourceInterpreter.fhirStore.loadTestingResources()
            } catch {
                AppDiagnostics.healthRecords.logError(error, context: "Loading sample health records")
            }
        } else {
            await standard.fetchRecordsFromHealthKit()
        }
        await fhirInterpretationModule.updateSchemas()
    }

    /// Ends the study on this device: the decision is kept, and the answers go out as the session's report.
    ///
    /// The report carries the questionnaire alone; there is no chat to add. A failed upload is retained like
    /// any other report and retried from the study home, which stays reachable behind the stop page.
    @MainActor
    private func stopStudy(with outcome: ScreeningOutcome) async {
        guard let inProgressStudy = fhirInterpretationModule.currentStudy else {
            return
        }
        do {
            try screening.record(outcome, for: inProgressStudy.study.id)
        } catch {
            AppDiagnostics.study.logError(error, context: "Recording the screening decision")
        }
        do {
            let report = try await StudyReportBuilder(interpretationModule: fhirInterpretationModule).writeReport(
                for: inProgressStudy,
                initialQuestionnaireResponse: questionnaireResponse,
                startTime: sessionStartTime,
                interactionMode: inProgressStudy.study.resolvedInteractionMode
            )
            _ = await StudyReportDelivery(uploader: uploader, pendingReports: pendingReports).deliver(reportAt: report, for: inProgressStudy.study)
        } catch {
            AppDiagnostics.report.logError(error, context: "Study report generation after screening")
        }
    }

    private func preloadInitialQuestionnaire() async {
        guard let study = fhirInterpretationModule.currentStudy?.study else {
            return
        }
        do {
            guard let url = try study.initialQuestionnaireURL(in: .main) else {
                return
            }
            _ = try await QuestionnaireLoader.shared.questionnaire(from: url)
        } catch is CancellationError {
            return
        } catch {
            AppDiagnostics.questionnaire.logError(error, context: "Questionnaire preload")
        }
    }
}
