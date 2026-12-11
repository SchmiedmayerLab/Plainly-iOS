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
    /// Whether chats stay closed until this survey is answered.
    let blocksChats: Bool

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
                Text(blocksChats ? "LONGITUDINAL_SURVEY_CARD_BLOCKING" : "LONGITUDINAL_SURVEY_CARD_PROMPT")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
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
/// keeps every chat closed until then.
struct LongitudinalHomeView: View {
    private enum ChatRoute: Hashable {
        case new(UUID)
        case existing(ChatSummary.ID)
    }

    let study: Study
    let enrollment: Enrollment

    @Environment(ParticipantAccount.self) private var participantAccount
    @Environment(FHIRInterpretationModule.self) private var interpretationModule
    @Environment(PlainlyStandard.self) private var standard
    @Environment(\.scenePhase) private var scenePhase

    @State private var data: ParticipantStudyData?
    @State private var loadError: AnyLocalizedError?
    @State private var isPreparingChat = true
    @State private var route: ChatRoute?
    @State private var presentedSurvey: SurveyOccurrence?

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
        .task {
            await start()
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
            chatsSection(data)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    route = .new(UUID())
                } label: {
                    Label("LONGITUDINAL_NEW_CHAT", systemImage: "square.and.pencil")
                }
                .disabled(!data.canChat || isPreparingChat)
                .accessibilityIdentifier("NewChatButton")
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
                    Label("LONGITUDINAL_STUDY_COMPLETED", systemImage: "flag.checkered")
                        .font(.headline)
                    Text("LONGITUDINAL_STUDY_COMPLETED_DESCRIPTION")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    /// One card per due survey, required ones first, each in a section of its own so it stands apart.
    private func surveyCards(_ data: ParticipantStudyData) -> some View {
        ForEach(data.outstandingSurveys) { occurrence in
            Section {
                Button {
                    presentedSurvey = occurrence
                } label: {
                    SurveyCard(occurrence: occurrence, blocksChats: occurrence.survey.isMandatory && data.isActive)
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
            if data.chats.isEmpty {
                let canStart = data.canChat && !isPreparingChat
                Button {
                    route = .new(UUID())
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
            model: LongitudinalChatModel(chatId: chatId, data: data, interpretationModule: interpretationModule),
            presentedSurvey: $presentedSurvey
        )
        .id(route)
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
