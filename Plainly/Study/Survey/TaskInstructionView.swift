//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import SwiftUI

struct TaskInstructionView: View {
    let task: Study.Task
    let userDisplayableCurrentTaskIdx: Int
    var isColumn = false
    let onDismiss: @MainActor () -> Void

    var body: some View {
        if isColumn {
            ScrollView {
                VStack(alignment: .leading) {
                    VStack(alignment: .leading) {
                        Text("Task \(userDisplayableCurrentTaskIdx)")
                            .font(.headline)
                        if let title = task.title {
                            Text(title).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    .padding([.horizontal, .top])
                    instructions
                }
            }
            .background(Color(UIColor.systemGroupedBackground))
        } else {
            BottomSheet {
                instructions
                    .navigationTitle("Task \(userDisplayableCurrentTaskIdx)")
                    .transforming {
                        if #available(iOS 26, *), let title = task.title {
                            $0.navigationSubtitle(title)
                        } else {
                            $0
                        }
                    }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem { closeButton } }
            }
            .background(Color(UIColor.systemGroupedBackground))
        }
    }

    @ViewBuilder private var instructions: some View {
        if let instructions = task.instructions {
            instructionsText(for: instructions)
        }
    }

    @ViewBuilder private var closeButton: some View {
        if #available(iOS 26, *) {
            Button(role: .close, action: onDismiss)
                .accessibilityIdentifier("CloseTaskInstructions")
        } else {
            Button(action: onDismiss) {
                Label("Dismiss", systemImage: "xmark")
            }
            .accessibilityIdentifier("CloseTaskInstructions")
        }
    }

    private func instructionsText(for instructions: String) -> some View {
        let text = if let markdown = try? AttributedString(markdown: instructions) {
            Text(markdown)
        } else {
            Text(instructions)
        }
        return text
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(UIColor.secondarySystemGroupedBackground))
            .cornerRadius(10)
            .padding()
    }
}
