//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveViews
import PlainlyShared
import SwiftUI


/// The onboarding's last step, where the participant joins a study, and which they come back to whenever they are in
/// none.
///
/// An enrollment code for a longitudinal study leads on to that study's consent and enrolls the participant; a code
/// for a single-session study starts a session of it, like scanning the study's QR code does. A session lasts until
/// the app is terminated (see ``Participation``).
struct JoinStudyStep: View {
    @Environment(ManagedNavigationStack.Path.self) private var path
    @Environment(StudyEnrollment.self) private var studyEnrollment: StudyEnrollment?
    @Environment(FHIRInterpretationModule.self) private var interpretationModule

    @State private var input = ""
    @State private var viewState: ViewState = .idle
    @State private var isPresentingQRCodeScanner = false
    /// The study a scanned QR code chose, which starts once the scanner is gone.
    @State private var scannedStudy: StudyQRCodeHandler.ScanResult?
    @FocusState private var isFocused: Bool

    /// Whether a QR code can start a session: not when every launch is for a longitudinal study, which only a code joins.
    private var scansQRCodes: Bool {
        Plainly.launchLongitudinalStudy == nil
    }

    var body: some View {
        PageView {
            PageHeader(
                title: "ENROLLMENT_CODE_TITLE",
                subtitle: scansQRCodes ? "ENROLLMENT_CODE_SUBTITLE" : "ENROLLMENT_CODE_SUBTITLE_CODE_ONLY",
                image: Image(systemName: "person.badge.key.fill") // swiftlint:disable:this accessibility_label_for_image
            )
        } content: {
            content
        } footer: {
            footer
        }
        .viewStateAlert(state: $viewState)
        .navigationBarBackButtonHidden(viewState == .processing)
        .qrCodeScanningSheet(
            isPresented: $isPresentingQRCodeScanner,
            onDismiss: startScannedSession,
            onSuccess: accept(qrCode:)
        )
    }

    @ViewBuilder private var content: some View {
        if let enrollment = studyEnrollment?.enrollment, let study = Study.enrollable(withId: enrollment.studyId) {
            // A reinstall keeps the account, and with it the enrollment; there is nothing left to enter.
            Label {
                Text("ENROLLMENT_CODE_ALREADY_ENROLLED \(study.title)")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if studyEnrollment != nil {
            TextField("ENROLLMENT_CODE_PLACEHOLDER", text: $input)
                .font(.title2.monospaced())
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)
                .submitLabel(.continue)
                .focused($isFocused)
                .padding()
                .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                .disabled(viewState == .processing)
                .accessibilityIdentifier("EnrollmentCodeField")
                .onSubmit {
                    Task {
                        await submit()
                    }
                }
        }
    }

    @ViewBuilder private var footer: some View {
        if studyEnrollment?.enrollment != nil {
            PageActions("ENROLLMENT_CODE_CONTINUE") {
                path.nextStep()
            }
        } else if studyEnrollment == nil {
            // Without Firebase, which checks codes, a QR code is the only way into a study.
            PageActions("ENROLLMENT_CODE_SCAN_QR_CODE") {
                isPresentingQRCodeScanner = true
            }
        } else if scansQRCodes {
            PageActions(
                primaryTitle: "ENROLLMENT_CODE_CONTINUE",
                primaryViewState: $viewState,
                primaryAction: {
                    try await join()
                },
                secondaryTitle: "ENROLLMENT_CODE_SCAN_QR_CODE",
                secondaryAction: {
                    isPresentingQRCodeScanner = true
                }
            )
            // Only joining needs a code; a QR code carries its own study.
            .actionButtonDisabled(.primary, EnrollmentCode(input) == nil && viewState != .processing)
        } else {
            PageActions("ENROLLMENT_CODE_CONTINUE", viewState: $viewState) {
                try await join()
            }
            .actionButtonDisabled(.primary, EnrollmentCode(input) == nil && viewState != .processing)
        }
    }

    private func submit() async {
        guard viewState != .processing, EnrollmentCode(input) != nil else {
            return
        }
        viewState = .processing
        do {
            try await join()
            viewState = .idle
        } catch {
            viewState = .error(AnyLocalizedError(error: error))
        }
    }

    private func join() async throws {
        guard let studyEnrollment, let code = EnrollmentCode(input) else {
            throw StudyEnrollment.EnrollmentError.invalidCode
        }
        isFocused = false
        let lookup = try await studyEnrollment.lookUp(code)
        if let launchStudy = Plainly.launchLongitudinalStudy, lookup.study.id != launchStudy.id {
            throw StudyEnrollment.EnrollmentError.otherStudy
        }
        guard let longitudinal = lookup.study.longitudinal else {
            interpretationModule.currentStudy = .starting(
                lookup.study,
                userInfo: InProgressStudy.userInfo(participantId: lookup.participantId)
            )
            path.nextStep()
            return
        }
        if lookup.alreadyEnrolled || longitudinal.consentDocument == nil {
            try await studyEnrollment.enroll(with: lookup, consentPDF: nil)
            path.nextStep()
        } else {
            path.append(customView: StudyConsentStep(lookup: lookup))
        }
    }

    private func accept(qrCode payload: String) -> QRCodeScanningResponse {
        guard scannedStudy == nil else {
            return .stopScanning
        }
        do {
            scannedStudy = try StudyQRCodeHandler.processQRCode(payload: payload)
            isPresentingQRCodeScanner = false
            return .stopScanning
        } catch {
            AppDiagnostics.study.logError(error, context: "Selecting study from QR code")
            return .rejected(reason: error.reason)
        }
    }

    /// Starts the session a QR code chose, once its scanner is gone: starting it closes the onboarding, which must not
    /// overlap with the scanner closing.
    private func startScannedSession() {
        guard let scannedStudy, interpretationModule.currentStudy == nil else {
            return
        }
        self.scannedStudy = nil
        interpretationModule.currentStudy = .starting(scannedStudy.study, userInfo: scannedStudy.userInfo)
        path.nextStep()
    }
}
