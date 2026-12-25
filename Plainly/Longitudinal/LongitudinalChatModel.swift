//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import GroveFoundation
import GroveLLM
import GroveLLMOpenAI
import Observation
import PlainlyShared


/// One chat of a longitudinal study: the messages the server holds, continued in the study's chat session.
///
/// Opening a chat starts a new conversation from the study's instructions and puts the stored messages back into
/// it, so the model sees the whole chat again rather than a response the provider might no longer keep. Every
/// message the participant sends and every answer they read is stored as soon as it is complete.
@MainActor
@Observable
final class LongitudinalChatModel {
    enum LoadState {
        case loading
        case ready
        case failed
    }

    /// The chat's document id; a new chat gets one before it exists on the server.
    let chatId: ChatSummary.ID
    let data: ParticipantStudyData
    private let interpretationModule: FHIRInterpretationModule
    private let chatSafety: ChatSafety

    private(set) var loadState: LoadState = .loading
    /// What the server holds of this chat, in order.
    private var storedMessages: [StoredMessage] = []
    /// Whether the chat has a document yet, which only its first message creates.
    private var exists: Bool

    var llmSession: LLMOpenAISession {
        guard let llmSession = interpretationModule.multipleResourceInterpreter.llmSession as? LLMOpenAISession else {
            preconditionFailure("Plainly requires a GroveLLM OpenAI session.")
        }
        return llmSession
    }

    /// Whether nothing has been written in this chat, so the participant opened it to start writing.
    var isNew: Bool {
        !exists
    }

    /// How many conversations the interpretation module has started, which tells the chat its session was replaced.
    var conversationGeneration: Int {
        interpretationModule.conversationGeneration
    }

    var title: String? {
        data.chats.first { $0.id == chatId }?.title
    }

    /// What the server has flagged this chat for, now or at an earlier time.
    var flaggedCategories: Set<ChatSafetyCategory> {
        data.flaggedChats[chatId] ?? []
    }

    var isProcessing: Bool {
        llmSession.state.representation == .processing
    }

    /// Whether the participant has written anything in this chat yet.
    var hasParticipantInput: Bool {
        llmSession.context.contains(where: \.isParticipantInput)
    }

    /// Whether the answer being waited for has started to arrive, after which it shows on its own.
    var isAnswerStreaming: Bool {
        guard let last = llmSession.context.last, case .assistant = last.role else {
            return false
        }
        return !last.content.isEmpty
    }

    /// Whether the participant's last message has no answer yet, e.g. because answering it failed last time.
    var awaitsResponse: Bool {
        llmSession.context.last { StoredMessage($0) != nil }?.isParticipantInput == true
    }

    /// - parameter chatId: The chat to pick up again, or `nil` for a new one.
    init(
        chatId: ChatSummary.ID?,
        data: ParticipantStudyData,
        interpretationModule: FHIRInterpretationModule,
        chatSafety: ChatSafety
    ) {
        self.chatId = chatId ?? UUID().uuidString
        self.exists = chatId != nil
        self.data = data
        self.interpretationModule = interpretationModule
        self.chatSafety = chatSafety
    }

    /// Starts the chat's conversation and fills it with the messages the server holds.
    ///
    /// Does nothing more once the task is cancelled: the participant left the chat while its messages loaded, and the
    /// session now belongs to whichever chat they opened next.
    func load() async {
        loadState = .loading
        interpretationModule.startNewConversation()
        chatSafety.open(chatId: chatId)
        if exists {
            do {
                storedMessages = try await data.messages(ofChat: chatId)
            } catch {
                AppDiagnostics.chat.logError(error, context: "Loading a chat's messages")
                loadState = .failed
                return
            }
        }
        // Firestore finishes a read even after the task that awaited it was cancelled.
        guard !Task.isCancelled else {
            return
        }
        restore()
        loadState = .ready
    }

    /// Offers the participant again what the server has flagged the chat for.
    func restoreSafetyNotices() {
        chatSafety.restore(flaggedCategories, inChat: chatId)
    }

    /// Puts the stored messages back into the session, after the interpretation module replaced it.
    func restore() {
        let present = Set(llmSession.context.map(\.id))
        for message in storedMessages where !present.contains(message.id) {
            llmSession.context.append(message.entity)
        }
    }

    /// Stores what the session holds that the server does not yet.
    func storeNewMessages() {
        guard loadState == .ready else {
            return
        }
        let stored = Set(storedMessages.map(\.id))
        for entity in llmSession.context where !stored.contains(entity.id) {
            guard let message = StoredMessage(entity) else {
                continue
            }
            data.save(message, inChat: chatId, createsChat: !exists)
            exists = true
            storedMessages.append(message)
        }
    }

    /// Answers the participant's last message, if it has no answer yet.
    func generateResponse() async throws {
        guard loadState == .ready, awaitsResponse, !isProcessing else {
            return
        }
        storeNewMessages()
        defer {
            storeNewMessages()
        }
        let correlationID = AppDiagnostics.correlationID()
        do {
            _ = try await interpretationModule.multipleResourceInterpreter.generateAssistantResponse()
        } catch is CancellationError {
            return
        } catch {
            AppDiagnostics.chat.logError(error, context: "Longitudinal chat response", correlationID: correlationID)
            throw error
        }
    }

    func cancel() {
        interpretationModule.multipleResourceInterpreter.cancel()
        storeNewMessages()
    }
}
