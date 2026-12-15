//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import SwiftUI


/// Puts up the help a verdict calls for, above whatever the view shows.
private struct ChatSafetySupportSheet: ViewModifier {
    let study: Study?
    let isEnabled: Bool

    @Environment(ChatSafety.self) private var chatSafety

    private var presentedNotice: Binding<ChatSafetyNotices.Notice?> {
        Binding {
            isEnabled ? chatSafety.presentedNotice : nil
        } set: { notice in
            if isEnabled {
                chatSafety.presentedNotice = notice
            }
        }
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: presentedNotice) { notice in
                ChatSafetySupportView(notice: notice, support: study?.safetySupport ?? .unitedStates, urgentCare: study?.urgentCare)
            }
    }
}


/// Who can help the participant right now, with everything to call or text one tap away.
///
/// - Important: The texts are placeholders until clinicians and the IRB have reviewed them.
struct ChatSafetySupportView: View {
    private static let emergencyCareNearby = URL(string: "https://maps.apple.com/?q=emergency%20room")

    let notice: ChatSafetyNotices.Notice
    let support: Study.SafetySupport
    let urgentCare: Study.UrgentCare?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Image(systemName: notice.symbol)
                        .font(.system(size: 44))
                        .foregroundStyle(.red)
                        .accessibilityHidden(true)
                    Text(title)
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("ChatSafetySupportTitle")
                    Text(message)
                    contacts
                        .padding(.vertical, 8)
                    Text("SAFETY_NOT_MONITORED")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("SAFETY_CLOSE") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var title: LocalizedStringResource {
        switch notice {
        case .crisis: "SAFETY_CRISIS_TITLE"
        case .emergency: "SAFETY_EMERGENCY_TITLE"
        case .unchecked, .medicalAdvice: "SAFETY_HELP_TITLE"
        }
    }

    private var message: LocalizedStringResource {
        switch notice {
        case .crisis: "SAFETY_CRISIS_MESSAGE \(support.crisisLine.name)"
        case .emergency: "SAFETY_EMERGENCY_MESSAGE \(support.emergencyNumber)"
        case .unchecked, .medicalAdvice: "SAFETY_HELP_MESSAGE \(support.crisisLine.name) \(support.emergencyNumber)"
        }
    }

    @ViewBuilder private var contacts: some View {
        VStack(spacing: 12) {
            if notice == .emergency {
                emergencyContacts
            } else {
                crisisContacts
            }
        }
        .controlSize(.large)
    }

    @ViewBuilder private var crisisContacts: some View {
        contact("SAFETY_CALL \(support.crisisLine.phoneNumber)", symbol: "phone.fill", url: support.crisisLine.phoneURL, isPrimary: true)
        contact("SAFETY_TEXT \(support.crisisLine.phoneNumber)", symbol: "message.fill", url: support.crisisLine.textMessageURL)
        contact("SAFETY_CALL_IN_DANGER \(support.emergencyNumber)", symbol: "staroflife.fill", url: support.emergencyURL)
    }

    @ViewBuilder private var emergencyContacts: some View {
        contact("SAFETY_CALL \(support.emergencyNumber)", symbol: "phone.fill", url: support.emergencyURL, isPrimary: true)
        if let urgentCare {
            contact("SAFETY_CALL \(urgentCare.name)", symbol: "stethoscope", url: urgentCare.phoneURL)
        }
        contact("SAFETY_FIND_EMERGENCY_CARE", symbol: "map.fill", url: Self.emergencyCareNearby)
    }

    @ViewBuilder
    private func contact(_ title: LocalizedStringResource, symbol: String, url: URL?, isPrimary: Bool = false) -> some View {
        if let url {
            let link = Link(destination: url) {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: symbol)
                        .accessibilityHidden(true)
                }
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
            }
            if isPrimary {
                link
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
            } else {
                link
                    .buttonStyle(.bordered)
            }
        }
    }
}


extension View {
    /// Shows participants who can help them as soon as the safety check finds that they may need it.
    ///
    /// - parameter isEnabled: `false` while another view with this modifier covers this one, and offers the help instead.
    func offersChatSafetySupport(for study: Study?, isEnabled: Bool = true) -> some View {
        modifier(ChatSafetySupportSheet(study: study, isEnabled: isEnabled))
    }
}


#if DEBUG
#Preview("Crisis") {
    ChatSafetySupportView(notice: .crisis, support: .unitedStates, urgentCare: nil)
}

#Preview("Unchecked") {
    ChatSafetySupportView(notice: .unchecked, support: .unitedStates, urgentCare: nil)
}

#Preview("Emergency") {
    ChatSafetySupportView(
        notice: .emergency,
        support: .unitedStates,
        urgentCare: .init(name: "Spine Center", phoneNumber: "(650) 725-5905")
    )
}
#endif
