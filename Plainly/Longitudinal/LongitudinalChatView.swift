//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveChat
import GroveFoundation
import GroveLLM
import GroveViews
import PlainlyShared
import SwiftUI


/// A chat of a longitudinal study, new or picked up again from the participant's list.
///
/// The composer closes while a required survey is due or once the study has ended; the participant can still read.
struct LongitudinalChatView: View {
    @State private var model: LongitudinalChatModel
    @State private var responseTask: Task<Void, Never>?
    @State private var generationError: AnyLocalizedError?
    /// Counts the participant's retries after a failed load; each one restarts the load in a task the view cancels.
    @State private var loadAttempt = 0
    /// The chat's only text field is its composer, which this focuses from outside.
    @FocusState private var isComposerFocused: Bool
    /// The survey the participant opened from the lock banner.
    @Binding private var presentedSurvey: SurveyOccurrence?

    private var participantMessageCount: Int {
        model.llmSession.context.count(where: \.isParticipantInput)
    }

    var body: some View {
        content
            .navigationTitle(model.title ?? String(localized: "LONGITUDINAL_NEW_CHAT"))
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                VStack(spacing: 0) {
                    ChatSafetyBanners(chatId: model.chatId)
                    lockBanner
                }
            }
            .task(id: loadAttempt) {
                await model.load()
                guard !Task.isCancelled else {
                    return
                }
                scheduleResponse()
            }
            .onChange(of: participantMessageCount) { _, _ in
                scheduleResponse()
            }
            // A schema update replaces the session; the chat goes on in the new one.
            .onChange(of: model.conversationGeneration) { _, _ in
                model.restore()
                scheduleResponse()
            }
            .onChange(of: model.flaggedCategories, initial: true) {
                model.restoreSafetyNotices()
            }
            .onChange(of: model.isProcessing) { _, _ in
                model.storeNewMessages()
            }
            .onDisappear {
                responseTask?.cancel()
                model.cancel()
            }
    }

    @ViewBuilder private var content: some View {
        switch model.loadState {
        case .loading:
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            ContentUnavailableView {
                Label("LONGITUDINAL_CHAT_LOAD_FAILED", systemImage: "exclamationmark.icloud")
            } actions: {
                Button("LONGITUDINAL_RETRY") {
                    loadAttempt += 1
                }
            }
        case .ready:
            chat
        }
    }

    @ViewBuilder private var chat: some View {
        @Bindable var llmSession = model.llmSession
        ChatView(
            $llmSession.context.chat,
            disableInput: !model.data.canChat,
            messagePendingAnimation: .manual(shouldDisplay: model.isProcessing && !model.isAnswerStreaming),
            messagesVisibility: .init(hiddenMessages: .all, toolCalls: .hidden, thinking: .hidden)
        )
        .focused($isComposerFocused)
        .onAppear {
            isComposerFocused = model.isNew && model.data.canChat
        }
        .chatAttachments([])
        .chatMessageActions([.followUp])
        .chatGenerating(model.isProcessing)
        .chatError(generationError) {
            generationError = nil
            scheduleResponse()
        }
        .overlay {
            if !model.hasParticipantInput && model.data.canChat {
                ContentUnavailableView(
                    "LONGITUDINAL_EMPTY_CHAT_TITLE",
                    systemImage: "text.bubble",
                    description: Text("LONGITUDINAL_EMPTY_CHAT_DESCRIPTION")
                )
                .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var lockBanner: some View {
        // Once the study ended, no survey reopens the chat, not even a closing one that is still due.
        if !model.data.isActive {
            Label("LONGITUDINAL_CHAT_LOCKED_ENDED", systemImage: "flag.checkered")
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.bar)
        } else if let survey = model.data.blockingSurvey {
            HStack {
                Label("LONGITUDINAL_CHAT_LOCKED_SURVEY", systemImage: "lock.fill")
                    .font(.subheadline)
                Spacer()
                Button("LONGITUDINAL_ANSWER_SURVEY") {
                    presentedSurvey = survey
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding()
            .background(.bar)
        }
    }

    init(model: LongitudinalChatModel, presentedSurvey: Binding<SurveyOccurrence?>) {
        self._model = State(initialValue: model)
        self._presentedSurvey = presentedSurvey
    }

    private func scheduleResponse() {
        guard model.awaitsResponse, model.data.canChat else {
            return
        }
        generationError = nil
        responseTask?.cancel()
        responseTask = Task {
            do {
                try await model.generateResponse()
            } catch {
                generationError = AnyLocalizedError(error: error)
            }
        }
    }
}
