//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import FirebaseFirestore
import Foundation
import GroveLLM
import GroveQuestionnaire
import GroveQuestionnaireFHIR
import struct ModelsR4.QuestionnaireResponse
import Observation
import PlainlyShared


/// A chat in the participant's list, as the server holds it.
struct ChatSummary: Identifiable, Hashable {
    let id: String
    let title: String?
    let preview: String?
    let lastActivityAt: Date
}


/// A message of a chat, as the server holds it: only what the participant wrote and the answers they read.
///
/// Tool calls and the records they returned stay on the device; a chat picked up again asks for records anew.
struct StoredMessage: Hashable {
    enum Role: String {
        case user
        case assistant
    }

    /// The id of the context entity the message was, which is also its document id.
    let id: UUID
    let role: Role
    let content: String
    let createdAt: Date

    /// The message as a context entity again, under the same id, so it is never stored twice.
    var entity: LLMContextEntity {
        LLMContextEntity(id: id, date: createdAt, role: role == .user ? .user : .assistant, content: content, complete: true)
    }

    /// The message a context entity is stored as, if it is one the participant sees.
    init?(_ entity: LLMContextEntity) {
        switch entity.role {
        case .user where entity.isParticipantInput && entity.complete && !entity.content.isEmpty:
            role = .user
        case .assistant where entity.complete && !entity.content.isEmpty:
            role = .assistant
        default:
            return nil
        }
        id = entity.id
        content = entity.content
        createdAt = entity.date
    }

    fileprivate init?(_ document: QueryDocumentSnapshot) {
        let data = document.data()
        guard let id = UUID(uuidString: document.documentID),
              let role = (data["role"] as? String).flatMap(Role.init(rawValue:)),
              let content = data["content"] as? String,
              let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() else {
            return nil
        }
        self.id = id
        self.role = role
        self.content = content
        self.createdAt = createdAt
    }
}


/// The first of a Firestore acknowledgement and its timeout.
@MainActor
final class WriteOutcome {
    private var result: Result<Void, any Error>?
    private var continuation: CheckedContinuation<Void, any Error>?

    var value: Void {
        get async throws {
            if let result {
                return try result.get()
            }
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
            }
        }
    }

    func complete(with error: (any Error)?) {
        guard result == nil else {
            return
        }
        let result: Result<Void, any Error> = error.map { .failure($0) } ?? .success(())
        self.result = result
        continuation?.resume(with: result)
        continuation = nil
    }
}


/// Firestore listeners that stop once their owner lets go of them.
private final class ListenerRegistrations {
    var all: [any ListenerRegistration] = []

    deinit {
        for registration in all {
            registration.remove()
        }
    }
}


/// The participant's chats and survey answers in their longitudinal study, kept in sync with Firestore.
///
/// Everything lives under `users/{uid}`: the device writes what the participant does and shows what the server
/// holds. Firestore's cache shows it right away and keeps writes made offline until they reach the server.
@MainActor
@Observable
final class ParticipantStudyData {
    enum WriteError: LocalizedError {
        case finalizing

        var errorDescription: String? {
            String(localized: "Your participation is being finalized, so this answer can no longer be saved.")
        }
    }

    let study: Study
    let timeline: EnrollmentTimeline

    /// The participant's chats, most recently active first.
    private(set) var chats: [ChatSummary] = []
    /// What the server's safety check flagged the participant's chats for; only the server writes it.
    private(set) var flaggedChats: [ChatSummary.ID: Set<ChatSafetyCategory>] = [:]
    /// The ids of the survey occurrences the participant answered, see ``SurveyOccurrence/id``.
    private(set) var answeredSurveys: Set<String> = []
    /// Whether the chats and answers on record have been read, which deciding what is due depends on.
    private(set) var isLoaded = false
    /// The moment what is due is worked out for, moved on by ``refresh()``.
    private(set) var now = Date.now
    /// How many attempts to finalize the participation are underway, manual and automatic ones alike.
    private var finalizingAttempts = 0

    @ObservationIgnored private let userDocument: DocumentReference
    /// Removed when this goes away, so a study the participant left stops following Firestore.
    @ObservationIgnored private let listeners = ListenerRegistrations()
    @ObservationIgnored private var hasLoadedChats = false
    @ObservationIgnored private var hasLoadedSurveys = false

    /// The survey occurrences the participant still owes, mandatory ones first.
    var outstandingSurveys: [SurveyOccurrence] {
        guard isLoaded else {
            return []
        }
        return timeline.outstandingSurveys(study.longitudinal?.surveys ?? [], answered: answeredSurveys, at: now)
    }

    /// The survey that keeps the participant from chatting, if any.
    var blockingSurvey: SurveyOccurrence? {
        outstandingSurveys.first { $0.survey.isMandatory }
    }

    /// Whether the study still runs; chats close once it ends.
    var isActive: Bool {
        timeline.isActive(at: now)
    }

    /// Where the study stands: running, wrapping up after its end, or over.
    var phase: EnrollmentTimeline.Phase {
        timeline.phase(at: now)
    }

    /// Whether the participant can start or continue a chat right now.
    var canChat: Bool {
        isLoaded && isActive && blockingSurvey == nil
    }

    /// The next moment the schedule changes on its own: a survey becoming due, the study ending, or its wrap-up.
    var nextScheduleChange: Date? {
        let surveyDate = timeline.nextDueDate(of: study.longitudinal?.surveys ?? [], after: now)
        let endDates = [timeline.endDate, timeline.wrapUpEndDate].compactMap { $0.flatMap { $0 > now ? $0 : nil } }
        return ([surveyDate].compactMap(\.self) + endDates).min()
    }

    /// Whether the participation is being finalized, which takes no more chat messages or survey answers: finalizing
    /// waits for the ones on their way to the server, and nothing would send a later one once the account is gone.
    var isFinalizing: Bool {
        finalizingAttempts > 0
    }

    init(userId: String, study: Study, enrollment: Enrollment) {
        self.study = study
        self.timeline = EnrollmentTimeline(
            enrolledAt: enrollment.enrolledAt,
            durationInDays: study.longitudinal?.durationInDays,
            wrapUpInDays: study.longitudinal?.wrapUpInDays ?? 0
        )
        self.userDocument = Firestore.firestore().collection("users").document(userId)
    }

    // MARK: Schedule

    /// Moves the schedule to the present, e.g. when the app comes back to the foreground.
    func refresh() {
        now = .now
    }

    /// Takes no more messages or answers until every attempt that began finalizing has ended.
    func beginFinalizing() {
        finalizingAttempts += 1
    }

    /// Ends an attempt that ``beginFinalizing()`` began; answers are taken again once none is left.
    func endFinalizing() {
        finalizingAttempts = max(0, finalizingAttempts - 1)
    }

    // MARK: Listening

    func startListening() {
        guard listeners.all.isEmpty else {
            return
        }
        listeners.all.append(
            userDocument.collection("chats")
                .whereField("studyId", isEqualTo: study.id)
                .addSnapshotListener { [weak self] snapshot, error in
                    MainActor.assumeIsolated {
                        self?.applyChats(snapshot, error: error)
                    }
                }
        )
        listeners.all.append(
            userDocument.collection("surveyResponses")
                .whereField("studyId", isEqualTo: study.id)
                .addSnapshotListener { [weak self] snapshot, error in
                    MainActor.assumeIsolated {
                        self?.applySurveyResponses(snapshot, error: error)
                    }
                }
        )
        listeners.all.append(
            userDocument.collection("flaggedChats")
                .whereField("studyId", isEqualTo: study.id)
                .addSnapshotListener { [weak self] snapshot, error in
                    MainActor.assumeIsolated {
                        self?.applyFlaggedChats(snapshot, error: error)
                    }
                }
        )
    }

    private func applyChats(_ snapshot: QuerySnapshot?, error: (any Error)?) {
        if let error {
            AppDiagnostics.study.logError(error, context: "Following the participant's chats")
        }
        guard let snapshot else {
            return
        }
        // Sorted here rather than by the query, which would need a composite index for the study filter.
        chats = snapshot.documents
            .compactMap { document -> ChatSummary? in
                let data = document.data()
                guard let lastActivityAt = (data["lastActivityAt"] as? Timestamp)?.dateValue() else {
                    return nil
                }
                return ChatSummary(
                    id: document.documentID,
                    title: data["title"] as? String,
                    preview: data["preview"] as? String,
                    lastActivityAt: lastActivityAt
                )
            }
            .sorted { $0.lastActivityAt > $1.lastActivityAt }
        hasLoadedChats = true
        isLoaded = hasLoadedChats && hasLoadedSurveys
    }

    private func applySurveyResponses(_ snapshot: QuerySnapshot?, error: (any Error)?) {
        if let error {
            AppDiagnostics.study.logError(error, context: "Following the participant's survey responses")
        }
        guard let snapshot else {
            return
        }
        answeredSurveys = Set(snapshot.documents.map(\.documentID))
        hasLoadedSurveys = true
        isLoaded = hasLoadedChats && hasLoadedSurveys
    }

    private func applyFlaggedChats(_ snapshot: QuerySnapshot?, error: (any Error)?) {
        if let error {
            AppDiagnostics.study.logError(error, context: "Following the participant's flagged chats")
        }
        guard let snapshot else {
            return
        }
        flaggedChats = snapshot.documents.reduce(into: [:]) { chats, document in
            let categories = document.data()["categories"] as? [String] ?? []
            chats[document.documentID] = Set(categories.compactMap(ChatSafetyCategory.init(rawValue:)))
        }
    }

    // MARK: Chats

    /// The messages of a chat, in the order they were written.
    func messages(ofChat chatId: ChatSummary.ID) async throws -> [StoredMessage] {
        let messages = userDocument.collection("chats").document(chatId).collection("messages")
        let snapshot = try await messages.order(by: "createdAt").getDocuments()
        return snapshot.documents.compactMap(StoredMessage.init)
    }

    /// Stores a message, creating its chat with the first one.
    ///
    /// Writes are not awaited: Firestore applies them to its cache at once and sends them in order once it can,
    /// so the chat is created on the server before the message that needs it.
    func save(_ message: StoredMessage, inChat chatId: ChatSummary.ID, createsChat: Bool) {
        guard !isFinalizing else {
            AppDiagnostics.chat.warning("Not saving a message while the participation is being finalized")
            return
        }
        let chat = userDocument.collection("chats").document(chatId)
        let preview = String(message.content.prefix(200))
        if createsChat {
            chat.setData([
                "studyId": study.id,
                "createdAt": Timestamp(date: message.createdAt),
                "lastActivityAt": Timestamp(date: message.createdAt),
                "title": Self.title(from: message.content),
                "preview": preview
            ]) { error in
                if let error {
                    AppDiagnostics.chat.logError(error, context: "Creating a chat")
                }
            }
        } else {
            chat.updateData([
                "lastActivityAt": Timestamp(date: message.createdAt),
                "preview": preview
            ]) { error in
                if let error {
                    AppDiagnostics.chat.logError(error, context: "Updating a chat's activity")
                }
            }
        }
        chat.collection("messages").document(message.id.uuidString).setData([
            "role": message.role.rawValue,
            "content": message.content,
            "createdAt": Timestamp(date: message.createdAt)
        ]) { error in
            if let error {
                AppDiagnostics.chat.logError(error, context: "Storing a chat message")
            }
        }
    }

    // MARK: Surveys

    /// Stores the answers to one occurrence of a survey; an occurrence can only ever be answered once.
    ///
    /// Waits for the server for a few seconds so a rejected answer can be reported; after that, the answer counts as
    /// given and reaches the server once the device is back online.
    func submit(
        _ responses: QuestionnaireResponses,
        for occurrence: SurveyOccurrence,
        startedAt: Date,
        locale: Locale
    ) async throws {
        guard !isFinalizing else {
            throw WriteError.finalizing
        }
        let survey = occurrence.survey
        let completedAt = Date.now
        var data: [String: Any] = [
            "studyId": study.id,
            "surveyId": survey.id,
            "occurrence": occurrence.index,
            "startedAt": Timestamp(date: startedAt),
            "completedAt": Timestamp(date: completedAt),
            "answers": Self.answers(to: survey, from: responses)
        ]
        do {
            let fhirResponse = try ModelsR4.QuestionnaireResponse(
                responses,
                renderedIn: locale,
                authored: completedAt,
                authoredTimeZone: .current
            )
            data["questionnaireResponse"] = String(decoding: try JSONEncoder().encode(fhirResponse), as: UTF8.self)
        } catch {
            // The flat answers carry everything the survey asked; the FHIR form is a convenience for analysis.
            AppDiagnostics.questionnaire.logError(error, context: "Encoding a survey response as FHIR")
        }
        let document = userDocument.collection("surveyResponses").document(occurrence.id)
        try await Self.write(data, to: document, waitingAtMost: .seconds(8))
    }
}


extension ParticipantStudyData {
    /// A chat is titled by the question it started with.
    private static func title(from content: String) -> String {
        let firstLine = content.split(whereSeparator: \.isNewline).first.map(String.init) ?? content
        return firstLine.count > 80 ? String(firstLine.prefix(79)) + "…" : firstLine
    }

    /// The answers in the flat shape study reports use, so both kinds of study are analysed the same way.
    private static func answers(to survey: ScheduledSurvey, from responses: QuestionnaireResponses) -> [[String: Any]] {
        survey.questions.enumerated().map { index, question in
            let questionId = Study.Task.questionId(at: index)
            let value = responses.responses[questionId as Questionnaire.Task.ID].value
            let questionText = if case .instructional(let text) = question.kind.variant {
                text.base
            } else {
                question.title.base
            }
            return [
                "questionId": questionId,
                "question": questionText,
                "answer": question.legacyAnswer(from: value),
                "isOptional": question.isOptional
            ]
        }
    }

    private static func write(_ data: [String: Any], to document: DocumentReference, waitingAtMost timeout: Duration) async throws {
        let outcome = WriteOutcome()
        startWrite(data, to: document, reportingTo: outcome)
        Task { @MainActor in
            try? await Task.sleep(for: timeout)
            outcome.complete(with: nil)
        }
        try await outcome.value
    }

    /// Sends the write without waiting for it, so the caller can stop waiting once the timeout passes.
    private static func startWrite(_ data: [String: Any], to document: DocumentReference, reportingTo outcome: WriteOutcome) {
        document.setData(data) { error in
            Task { @MainActor in
                outcome.complete(with: error)
            }
        }
    }
}
