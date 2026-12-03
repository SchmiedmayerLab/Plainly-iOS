//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import SwiftUI


struct StudyChatToolbar: ToolbarContent {
    var model: StudyChatViewModel
    let showsInstructionColumn: Bool
    let onDismiss: @MainActor () -> Void

    private var enableContinueAction: Bool {
        model.shouldEnableContinueToNextTaskAction
    }

    private var nextPlacement: ToolbarItemPlacement {
        #if canImport(SwiftUI, _version: 8.0)
        if #available(iOS 27, *) {
            return .topBarPinnedTrailing
        }
        #endif
        return .primaryAction
    }

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            dismissButton
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if model.study.defaultExplanationLevel != nil {
                explanationLevelButton
            }
            viewInstructionsButton
        }
        if model.navigationState != .completed {
            ToolbarItem(placement: nextPlacement) {
                continueButton
                    .buttonStyle(.borderedProminent)
                    .tint(.accentColor)
            }
        }
    }

    @ViewBuilder private var dismissButton: some View {
        @Bindable var model = model
        Button {
            model.isDismissDialogPresented = true
        } label: {
            Label("Dismiss", systemImage: "xmark")
        }
        .disabled(model.isProcessing)
        .confirmationDialog(
            "Going back will reset your chat history.",
            isPresented: $model.isDismissDialogPresented,
            titleVisibility: .visible,
            actions: {
                Button("Yes", role: .destructive, action: onDismiss)
                Button("No", role: .cancel) {}
            },
            message: {
                Text("Do you want to continue?")
            }
        )
    }

    private var explanationLevelButton: some View {
        Button {
            model.presentedSheet = .explanationLevel(keepingInstructions: showsInstructionColumn)
        } label: {
            Label("Explanation Detail", systemImage: "slider.horizontal.3")
        }
    }

    private var viewInstructionsButton: some View {
        Button {
            model.presentedSheet = showsInstructionColumn ? nil : .instructions
        } label: {
            if showsInstructionColumn {
                Label("Hide Instructions", systemImage: "info.circle.fill")
            } else {
                Label("View Instructions", systemImage: "info.circle")
            }
        }
        .accessibilityIdentifier(showsInstructionColumn ? "CloseTaskInstructions" : "ViewTaskInstructions")
        .accessibilityAddTraits(showsInstructionColumn ? .isSelected : [])
        .disabled(!showsInstructionColumn && model.isTaskIntructionButtonDisabled)
    }

    private var continueButton: some View {
        Button {
            model.advance()
        } label: {
            Label("Next Task", systemImage: "arrow.forward.circle")
                .accessibilityLabel("Next Task")
        }
        .disabled(!enableContinueAction)
    }
}
