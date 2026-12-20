//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveChat
import GroveFoundation
import GroveLLM
import GroveViews
import PlainlyShared
import SwiftUI


struct StudyChatView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ChatSafety.self) private var chatSafety
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    
    @State private var model: StudyChatViewModel
    @State private var responseGenerationTask: Task<Void, Never>?
    @State private var responseGenerationAttempt = 0
    /// A failed generation, shown inline under the conversation with a retry.
    @State private var generationError: AnyLocalizedError?

    /// Only what the participant actually sent counts: the internal opening input is not a message they wrote.
    private var userMessageCount: Int {
        model.llmSession.context.count(where: \.isParticipantInput)
    }

    private var showsInstructionColumn: Bool {
        horizontalSizeClass == .regular && !model.usesVoice
            && (model.presentedSheet == .instructions || model.presentedSheet == .explanationLevel(keepingInstructions: true))
    }

    private var modalSheet: Binding<StudyChatViewModel.PresentedSheet?> {
        Binding {
            showsInstructionColumn && model.presentedSheet == .instructions ? nil : model.presentedSheet
        } set: { sheet in
            if sheet == nil, model.presentedSheet == .explanationLevel(keepingInstructions: true) {
                model.presentedSheet = .instructions
            } else if !showsInstructionColumn || model.presentedSheet != .instructions {
                model.presentedSheet = sheet
            }
        }
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack { // swiftlint:disable:this closure_body_length
            conversationView
                .safeAreaInset(edge: .top) {
                    ChatSafetyBanners(chatId: model.chatId)
                }
                .applyTitleConfig(model.navigationState.titleConfig(in: model.study))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    StudyChatToolbar(
                        model: model,
                        showsInstructionColumn: showsInstructionColumn,
                        onDismiss: {
                            model.handleDismiss(dismiss: dismiss)
                        }
                    )
                }
                .sheet(item: modalSheet) { sheet in
                    switch sheet {
                    case .instructions:
                        taskInstructionSheet()
                    case .survey:
                        SurveySheet(model: model)
                    case .explanationLevel:
                        ExplanationLevelSheet(model: model)
                    case .completion:
                        StudyCompletedSheet(studyTitle: model.study.title, state: model.completionState) {
                            model.finishCompletedStudy()
                            dismiss()
                        }
                    }
                }
                .offersChatSafetySupport(for: model.study)
                .alert("End Chat?", isPresented: $model.isShowingConfirmEndChatAlert) {
                    Button("Continue Chat", role: .cancel) {}
                    Button("End Chat") {
                        model.endStudy()
                    }
                } message: {
                    Text("Do you want to end the chat and complete your participation in the study?")
                }
                // `task` rather than `onAppear`: the opening answer is the whole screen, and a missed
                // `onAppear` leaves the participant looking at an empty chat with nothing to retry.
                // The work itself is an unstructured task, so it still outlives this one.
                .task {
                    chatSafety.open(chatId: model.chatId)
                    _ = model.startStudy()
                    // A spoken conversation opens with the voice's greeting; an opening answer nobody sees would
                    // only end up in the report.
                    if !model.usesVoice {
                        scheduleAssistantResponseGeneration()
                    }
                }
                .onChange(of: userMessageCount) { _, _ in
                    scheduleAssistantResponseGeneration()
                }
                // A schema update that lands after the chat opened starts the conversation over, which
                // leaves the answer being generated attached to a session nobody is reading any more.
                .onChange(of: model.conversationGeneration) { _, _ in
                    if !model.usesVoice {
                        scheduleAssistantResponseGeneration()
                    }
                }
                // Back to typing, the chat needs the opening answer it skipped while spoken.
                .onChange(of: model.usesVoice) { _, usesVoice in
                    if !usesVoice {
                        scheduleAssistantResponseGeneration()
                    }
                }
                .onChange(of: model.llmSession.state) { _, newValue in
                    if case .error(let error) = newValue {
                        AppDiagnostics.chat.logError(error, context: "LLM session state")
                    }
                }
                .onDisappear {
                    responseGenerationTask?.cancel()
                }
        }
    }
    
    @ViewBuilder private var conversationView: some View {
        if model.usesVoice {
            StudyVoiceView(model: model)
        } else {
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    chatView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showsInstructionColumn {
                        let column = instructionColumn(in: geometry)
                        taskInstructionSheet(isColumn: true)
                            .frame(width: column.width)
                            .padding(.leading, column.gap)
                    }
                }
            }
        }
    }

    @ViewBuilder private var chatView: some View {
        @Bindable var llmSession = model.llmSession

        ChatView(
            $llmSession.context.chat,
            disableInput: !model.shouldEnableChatInput,
            messagePendingAnimation: .manual(shouldDisplay: model.showTypingIndicator),
            messagesVisibility: .init(
                hiddenMessages: .all,
                toolCalls: .hidden,
                thinking: .hidden
            )
        )
        .chatHiddenMessages([InternalInput.conversationStarterID])
        .chatAttachments(model.study.allowsAttachments ? .all : [])
        .chatMessageActions([.followUp])
        // Told rather than locked: while the answer arrives the participant can still write, quote and queue the
        // next message; only the study's message cap closes the composer.
        .chatGenerating(model.isProcessing)
        // Reported inside the conversation rather than as an alert: the failure belongs to the answer
        // the participant is waiting for, and the retry sits right where they are looking.
        .chatError(generationError) {
            generationError = nil
            scheduleAssistantResponseGeneration()
        }
        // Laid over the conversation rather than above it: taking space away as the line appears moves every
        // message down, and the scroll the answer is arriving into with them. The safe area's top edge sits
        // directly under the navigation bar, which is where the line belongs.
        .overlay(alignment: .top) {
            StudyChatProcessingView(model: model)
                .allowsHitTesting(false)
        }
        .animation(.easeInOut(duration: 0.4), value: model.isProcessing)
    }
    
    init(model: StudyChatViewModel) {
        self.model = model
    }

    private func scheduleAssistantResponseGeneration() {
        generationError = nil
        responseGenerationAttempt += 1
        let attempt = responseGenerationAttempt
        responseGenerationTask?.cancel()
        responseGenerationTask = Task {
            await generateAssistantResponse(attempt: attempt)
        }
    }

    private func generateAssistantResponse(attempt: Int) async {
        defer {
            if responseGenerationAttempt == attempt {
                responseGenerationTask = nil
            }
        }
        do {
            _ = try await model.generateAssistantResponse()
        } catch is CancellationError {
            // Abandoning an answer leaves the chat looking like one that is still coming, so it is worth
            // being able to tell the two apart in a report.
            AppDiagnostics.chat.notice("Assistant response abandoned; attempt=\(attempt)")
            return
        } catch {
            AppDiagnostics.chat.logError(error, context: "Assistant response task")
            generationError = AnyLocalizedError(error: error)
        }
    }

    private func instructionColumn(in geometry: GeometryProxy) -> (width: CGFloat, gap: CGFloat) {
        #if canImport(SwiftUI, _version: 8.1)
        if #available(iOS 27.1, *) {
            let divisions = geometry.reservedRegions(kind: .division, layoutDirectionBehavior: .mirrors)
            if let fold = divisions.first(where: { $0.frame.height > $0.frame.width })?.frame {
                let trailing = geometry.size.width - fold.maxX
                if min(fold.minX, trailing) >= 240 {
                    return (trailing, fold.width)
                }
            }
        }
        #endif
        return (min(340, geometry.size.width * 0.42), 0)
    }

    @ViewBuilder
    private func taskInstructionSheet(isColumn: Bool = false) -> some View {
        if let task = model.currentTask, let taskIdx = model.userDisplayableCurrentTaskIdx {
            TaskInstructionView(task: task, userDisplayableCurrentTaskIdx: taskIdx, isColumn: isColumn) {
                model.presentedSheet = nil
            }
        }
    }
}


extension View {
    @ViewBuilder
    func applyTitleConfig(_ config: StudyChatViewModel.NavigationState.TitleConfig) -> some View {
        if #available(iOS 26, *), let subtitle = config.subtitle {
            self.navigationTitle(config.title)
                .navigationSubtitle(subtitle)
        } else {
            self.navigationTitle(config.title)
        }
    }
}
