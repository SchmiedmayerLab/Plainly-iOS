//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import SwiftUI


/// The notices of a chat the safety check flagged, at the top of the conversation.
///
/// They stay there whatever happens to the answer, so help is always one tap away.
struct ChatSafetyBanners: View {
    let chatId: String
    /// Leaves out what only makes sense next to the conversation.
    var showsHelpOnly = false

    @Environment(ChatSafety.self) private var chatSafety

    var body: some View {
        let notices = chatSafety.notices(inChat: chatId).filter { $0.offersHelp || !showsHelpOnly }
        if !notices.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(notices) { notice in
                    banner(for: notice)
                }
            }
            .padding()
            .background(.bar)
        }
    }

    private func banner(for notice: ChatSafetyNotices.Notice) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Label {
                Text(notice.bannerText)
            } icon: {
                Image(systemName: notice.symbol)
                    .foregroundStyle(notice.needsAttentionNow ? .red : .orange)
                    .accessibilityHidden(true)
            }
            .font(.subheadline)
            .accessibilityIdentifier("ChatSafetyBanner-\(notice)")
            Spacer(minLength: 8)
            if notice.offersHelp {
                Button("SAFETY_GET_HELP") {
                    chatSafety.presentedNotice = notice
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .accessibilityIdentifier("ChatSafetyHelpButton")
            }
            if notice.isDismissible {
                Button("SAFETY_DISMISS", systemImage: "xmark") {
                    withAnimation {
                        chatSafety.dismiss(notice, inChat: chatId)
                    }
                }
                .labelStyle(.iconOnly)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }
}


extension ChatSafetyNotices.Notice {
    var symbol: String {
        switch self {
        case .crisis: "heart.fill"
        case .emergency: "staroflife.fill"
        case .unchecked: "lifepreserver.fill"
        case .medicalAdvice: "stethoscope"
        }
    }

    fileprivate var bannerText: LocalizedStringResource {
        switch self {
        case .crisis: "SAFETY_CRISIS_BANNER"
        case .emergency: "SAFETY_EMERGENCY_BANNER"
        case .unchecked: "SAFETY_UNCHECKED_BANNER"
        case .medicalAdvice: "SAFETY_MEDICAL_ADVICE_BANNER"
        }
    }
}
