//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import SwiftUI


/// Lets the participant say how much clinical detail they want, mid-conversation.
struct ExplanationLevelSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @Bindable var model: StudyChatViewModel

    /// The experimental voice switch, offered only while trying things out and only where the study is typed.
    private var showsVoiceMode: Bool {
        Deployment.isDevelopment && model.study.resolvedInteractionMode == .chat
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Toggle(isOn: $model.isExplanationLevelEnabled.animation(.easeInOut(duration: 0.2))) {
                        Text("Set the level of detail")
                            .font(.subheadline.weight(.medium))
                    }

                    Text("Off, answers follow the study's own style. On, you choose how much detail they carry.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if model.isExplanationLevelEnabled {
                        levelSelection
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    if showsVoiceMode {
                        voiceMode
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .navigationTitle("Explanation Detail")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    doneButton
                }
            }
        }
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.height(preferredHeight)])
    }

    private var preferredHeight: CGFloat {
        (model.isExplanationLevelEnabled ? 340 : 200) + (showsVoiceMode ? 100 : 0)
    }

    /// Experimental: the same chat, spoken. Flipping it swaps the conversation area in place; the record stays one.
    @ViewBuilder private var voiceMode: some View {
        Divider()
            .padding(.vertical, 4)
        Toggle(isOn: $model.isVoiceModeEnabled.animation(.easeInOut(duration: 0.2))) {
            Text("Talk instead of typing")
                .font(.subheadline.weight(.medium))
        }
        .accessibilityIdentifier("VoiceModeToggle")
        Text("Experimental. Plainly listens and answers aloud, on the same conversation. Switch back at any time.")
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    /// The confirm role draws the system's own glyph, so the sheet dismisses the way every other one does on this OS
    /// rather than with a word of its own.
    @ViewBuilder private var doneButton: some View {
        Group {
            if #available(iOS 26.0, *) {
                Button(role: .confirm) {
                    dismiss()
                }
            } else {
                Button("Done") {
                    dismiss()
                }
            }
        }
        .accessibilityIdentifier("ExplanationLevelConfirm")
    }

    @ViewBuilder private var levelSelection: some View {
        VStack(alignment: .leading, spacing: 12) {
            let picker = Picker("Detail", selection: $model.explanationLevel) {
                ForEach(ExplanationLevel.allCases) { level in
                    Text(level.label).tag(level)
                }
            }
            .accessibilityLabel("Explanation Detail")
            if dynamicTypeSize.isAccessibilitySize {
                picker.pickerStyle(.menu)
            } else {
                picker.pickerStyle(.segmented)
            }

            Text(model.explanationLevel.explainer)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .animation(.easeInOut(duration: 0.2), value: model.explanationLevel)

            Text("This applies to the next answer. You can change it whenever you like.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
    }
}
