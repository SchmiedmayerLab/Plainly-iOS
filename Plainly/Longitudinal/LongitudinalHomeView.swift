//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveFHIRMockPatients
import GroveFoundation
import GroveHealthKit
import GroveViews
import PlainlyShared
import SwiftUI


/// A survey that is due, shown as a card at the top of the home. The participant opens it with a tap.
private struct SurveyCard: View {
    let occurrence: SurveyOccurrence

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "list.clipboard.fill")
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(Color.accentColor.gradient, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(occurrence.survey.isMandatory ? "LONGITUDINAL_SURVEY_REQUIRED" : "LONGITUDINAL_SURVEY_OPTIONAL")
                    .font(.caption.bold())
                    .foregroundStyle(Color.accentColor)
                Text(occurrence.survey.title)
                    .font(.headline)
                if !occurrence.survey.isMandatory {
                    Text("LONGITUDINAL_SURVEY_CARD_PROMPT")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.footnote.bold())
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
    }
}


private struct ChatRow: View {
    let chat: ChatSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(chat.title ?? String(localized: "LONGITUDINAL_UNTITLED_CHAT"))
                    .font(.headline)
                    .lineLimit(1)
                Spacer()
                Text(chat.lastActivityAt, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let preview = chat.preview {
                Text(preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
    }
}


/// The home of a participant enrolled in a longitudinal study: their surveys and their chats.
///
/// The participant starts a chat whenever they like and can open any earlier one, most recently active first.
/// Each survey that is due sits as a card at the top until the participant taps it and answers it; a mandatory one
/// keeps every chat closed until then, and starting one says so. Once the study ends, a wrap-up thanks the
/// participant and leaves their chats to read; when it is over, or when they finalize their participation earlier,
/// the app signs them out and starts over.
struct LongitudinalHomeView: View {
    private enum ChatRoute: Hashable {
        case new(UUID)
        case existing(ChatSummary.ID)
    }

    /// A mandatory survey that has to be answered before what the participant asked for.
    private struct SurveyRequest {
        enum Purpose {
            case chat
            case finalize
        }

        let occurrence: SurveyOccurrence
        let purpose: Purpose
    }

    let study: Study
    let enrollment: Enrollment

    @Environment(ParticipantAccount.self) private var participantAccount
    @Environment(StudyEnrollment.self) private var studyEnrollment
    @Environment(FHIRInterpretationModule.self) private var interpretationModule
    @Environment(ChatSafety.self) private var chatSafety
    @Environment(PlainlyStandard.self) private var standard
    @Environment(\.scenePhase) private var scenePhase

    @State private var data: ParticipantStudyData?
    @State private var loadError: AnyLocalizedError?
    @State private var isPreparingChat = true
    @State private var route: ChatRoute?
    @State private var presentedSurvey: SurveyOccurrence?
    @State private var surveyRequest: SurveyRequest?
    @State private var isConfirmingFinalization = false
    @State private var finalizationState: ViewState = .idle

    var body: some View {
        NavigationStack {
            Group {
                if let data {
                    home(data)
                } else if let loadError {
                    ContentUnavailableView {
                        Label("LONGITUDINAL_LOAD_FAILED", systemImage: "exclamationmark.icloud")
                    } description: {
                        Text(loadError.localizedDescription)
                    } actions: {
                        Button("LONGITUDINAL_RETRY") {
                            Task {
                                await start()
                            }
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(study.title)
            .navigationDestination(item: $route) { route in
                if let data {
                    chat(route, data: data)
                }
            }
        }
        .sheet(item: $presentedSurvey) { occurrence in
            if let data {
                ScheduledSurveySheet(occurrence: occurrence, data: data)
            }
        }
        // On the home rather than the chat, since the verdict may arrive just after the participant left the chat.
        .offersChatSafetySupport(for: study)
        .alert(
            "LONGITUDINAL_SURVEY_ALERT_TITLE",
            isPresented: Binding(get: { surveyRequest != nil }, set: { if !$0 { surveyRequest = nil } }),
            presenting: surveyRequest
        ) { request in
            Button("LONGITUDINAL_ALERT_CANCEL", role: .cancel) {}
            Button("LONGITUDINAL_SURVEY_ALERT_OPEN") {
                presentedSurvey = request.occurrence
            }
        } message: { request in
            switch request.purpose {
            case .chat:
                Text("LONGITUDINAL_SURVEY_ALERT_CHAT \(request.occurrence.survey.title)")
            case .finalize:
                Text("LONGITUDINAL_SURVEY_ALERT_FINALIZE \(request.occurrence.survey.title)")
            }
        }
        .alert("LONGITUDINAL_FINALIZE_ALERT_TITLE", isPresented: $isConfirmingFinalization) {
            Button("LONGITUDINAL_ALERT_CANCEL", role: .cancel) {}
            Button("LONGITUDINAL_FINALIZE_ALERT_CONFIRM", role: .destructive) {
                Task {
                    await finalizeOnRequest()
                }
            }
        } message: {
            Text("LONGITUDINAL_FINALIZE_ALERT_MESSAGE")
        }
        .task {
            await start()
        }
        .viewStateAlert(state: $finalizationState)
        .task(id: data?.phase) {
            // The participant's time in the study is over: sign them out and start over, whether or not they finalized.
            // Retried while the app stays open, and at every launch, until their answers have all reached the study.
            guard data?.phase == .over else {
                return
            }
            while !Task.isCancelled {
                do {
                    try await finalize()
                    return
                } catch {
                    AppDiagnostics.study.logError(error, context: "Finalizing participation after the wrap-up")
                }
                try? await Task.sleep(for: .seconds(30))
            }
        }
        .task(id: data?.nextScheduleChange) {
            await refreshAtNextScheduleChange()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                data?.refresh()
            }
        }
    }

    private func home(_ data: ParticipantStudyData) -> some View {
        List {
            surveyCards(data)
            statusSection(data)
            if data.phase == .wrappingUp {
                finalizationSection(data)
            }
            chatsSection(data)
        }
        .toolbar {
            if data.isActive {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        startNewChat(data)
                    } label: {
                        Label("LONGITUDINAL_NEW_CHAT", systemImage: "square.and.pencil")
                    }
                    .disabled(!data.isLoaded || isPreparingChat)
                    .accessibilityIdentifier("NewChatButton")
                }
            }
        }
    }

    private func statusSection(_ data: ParticipantStudyData) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if data.isActive {
                    if let duration = study.longitudinal?.durationInDays {
                        Text("LONGITUDINAL_DAY \(data.timeline.day(of: data.now) + 1) \(duration)")
                            .font(.headline)
                        ProgressView(value: Double(data.timeline.day(of: data.now) + 1), total: Double(duration))
                    }
                    Text(study.explainer)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Label("LONGITUDINAL_WRAP_UP_TITLE", systemImage: "heart.fill")
                        .font(.headline)
                    if let lastDay = data.timeline.wrapUpEndDate.flatMap({ Calendar.current.date(byAdding: .day, value: -1, to: $0) }) {
                        Text("LONGITUDINAL_WRAP_UP_DESCRIPTION \(lastDay, format: .dateTime.month(.wide).day())")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func finalizationSection(_ data: ParticipantStudyData) -> some View {
        Section {
            Button("LONGITUDINAL_FINALIZE") {
                if let survey = data.blockingSurvey {
                    surveyRequest = SurveyRequest(occurrence: survey, purpose: .finalize)
                } else {
                    isConfirmingFinalization = true
                }
            }
            // Until the answers are read, a required survey that is still due would not show.
            .disabled(!data.isLoaded || finalizationState == .processing)
            .accessibilityIdentifier("FinalizeParticipationButton")
        }
    }

    /// One card per due survey, required ones first, each in a section of its own so it stands apart.
    private func surveyCards(_ data: ParticipantStudyData) -> some View {
        ForEach(data.outstandingSurveys) { occurrence in
            Section {
                Button {
                    presentedSurvey = occurrence
                } label: {
                    SurveyCard(occurrence: occurrence)
                }
                .foregroundStyle(.primary)
                .listRowBackground(Color.accentColor.opacity(0.12))
                .accessibilityIdentifier("Survey-\(occurrence.id)")
            }
        }
    }

    @ViewBuilder
    private func chatsSection(_ data: ParticipantStudyData) -> some View {
        Section {
            if data.chats.isEmpty && data.isActive {
                let canStart = data.isLoaded && !isPreparingChat
                Button {
                    startNewChat(data)
                } label: {
                    Label("LONGITUDINAL_START_FIRST_CHAT", systemImage: "plus.bubble")
                }
                .disabled(!canStart)
                // A list row keeps its text dark when disabled, which reads as tappable; grey it out instead.
                .foregroundStyle(canStart ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            ForEach(data.chats) { chat in
                Button {
                    route = .existing(chat.id)
                } label: {
                    ChatRow(chat: chat)
                }
                .disabled(isPreparingChat)
                .foregroundStyle(.primary)
            }
        } header: {
            Text("LONGITUDINAL_CHATS_HEADER")
        }
    }

    @ViewBuilder
    private func chat(_ route: ChatRoute, data: ParticipantStudyData) -> some View {
        let chatId: ChatSummary.ID? = switch route {
        case .new:
            nil
        case .existing(let id):
            id
        }
        LongitudinalChatView(
            model: LongitudinalChatModel(
                chatId: chatId,
                data: data,
                interpretationModule: interpretationModule,
                chatSafety: chatSafety
            ),
            presentedSurvey: $presentedSurvey
        )
        .id(route)
    }
}


extension LongitudinalHomeView {
    /// Opens a new chat, or says which survey has to be answered first.
    private func startNewChat(_ data: ParticipantStudyData) {
        if let survey = data.blockingSurvey {
            surveyRequest = SurveyRequest(occurrence: survey, purpose: .chat)
        } else {
            route = .new(UUID())
        }
    }

    /// Finalizes the participation the participant confirmed, unless a required survey became due in the meantime.
    private func finalizeOnRequest() async {
        if let survey = data?.blockingSurvey {
            surveyRequest = SurveyRequest(occurrence: survey, purpose: .finalize)
            return
        }
        finalizationState = .processing
        do {
            try await finalize()
            finalizationState = .idle
        } catch {
            finalizationState = .error(AnyLocalizedError(error: error))
        }
    }

    /// Ends the participant's time in the study on this device, which takes them back to the onboarding.
    private func finalize() async throws {
        // Nothing new may start: finalizing only waits for the messages and answers already on their way.
        let data = data
        data?.beginFinalizing()
        presentedSurvey = nil
        defer {
            data?.endFinalizing()
        }
        try await studyEnrollment.finalizeParticipation { [interpretationModule, chatSafety] in
            chatSafety.reset()
            // Otherwise the study's chat would stay selected and show as a single session once the onboarding is done.
            interpretationModule.currentStudy = nil
        }
    }

    /// Reads the participant's data and gets the study's chat ready, with their health records.
    private func start() async {
        loadError = nil
        let userId: String
        do {
            userId = try await participantAccount.userId()
        } catch {
            loadError = AnyLocalizedError(error: error)
            return
        }
        if data == nil {
            let data = ParticipantStudyData(userId: userId, study: study, enrollment: enrollment)
            data.startListening()
            self.data = data
        }
        await prepareChat()
    }

    private func prepareChat() async {
        isPreparingChat = true
        defer {
            isPreparingChat = false
        }
        if interpretationModule.currentStudy?.study.id != study.id {
            interpretationModule.currentStudy = .starting(study, userInfo: InProgressStudy.userInfo(participantId: enrollment.participantId))
        }
        if FeatureFlags.usesSampleHealthRecords {
            do {
                try await interpretationModule.multipleResourceInterpreter.fhirStore.loadTestingResources()
            } catch {
                AppDiagnostics.healthRecords.logError(error, context: "Loading sample health records")
            }
        } else {
            await standard.fetchRecordsFromHealthKit()
        }
        await interpretationModule.updateSchemas()
    }

    private func refreshAtNextScheduleChange() async {
        guard let next = data?.nextScheduleChange else {
            return
        }
        // A minute after midnight rather than at it, so the day has turned over in the timeline's calendar.
        try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 60)))
        guard !Task.isCancelled else {
            return
        }
        data?.refresh()
    }
}
