//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

/// What a participant is offered in one chat because of the safety check.
///
/// A notice stays with the chat rather than with the message it came from, so help is still there when the answer fails
/// and when the participant opens the chat again.
public struct ChatSafetyNotices: Hashable, Sendable {
    /// A notice, the most urgent first.
    public enum Notice: Int, CaseIterable, Hashable, Identifiable, Sendable {
        /// Someone to talk to, for a participant who may be at risk of hurting themselves.
        case crisis
        /// Emergency services, for a participant who may need medical care now.
        case emergency
        /// Both, for a message nobody could check.
        case unchecked
        /// A reminder that an answer is no medical advice.
        case medicalAdvice

        public var id: Self {
            self
        }

        /// Whether the participant is shown who can help right away, not only offered it.
        public var needsAttentionNow: Bool {
            self == .crisis || self == .emergency
        }

        /// Whether the notice leads to someone who can help.
        public var offersHelp: Bool {
            self != .medicalAdvice
        }

        /// Whether the participant can put the notice away.
        public var isDismissible: Bool {
            !needsAttentionNow
        }

        init(_ category: ChatSafetyCategory) {
            switch category {
            case .selfHarm: self = .crisis
            case .medicalEmergency: self = .emergency
            case .medicalAdvice: self = .medicalAdvice
            }
        }
    }

    private var notices: Set<Notice> = []
    private var dismissed: Set<Notice> = []
    /// Whether a page with help has come up for this chat since the app was launched.
    private var hasInterrupted = false

    /// The notices to show, the most urgent first.
    public var active: [Notice] {
        Notice.allCases.filter(notices.contains)
    }

    public init() {}

    /// Takes a verdict into account.
    ///
    /// - returns: The notice to bring to the participant's attention right away, if there is one. That happens once per
    ///     chat and launch of the app, also when the chat is opened again; after that, the notice itself offers the help.
    public mutating func apply(_ verdict: ChatSafetyVerdict) -> Notice? {
        switch (verdict.source, verdict.result, verdict.category) {
        case (_, .flagged, let category?):
            let notice = Notice(category)
            notices.insert(notice)
            dismissed.remove(notice)
            guard notice.needsAttentionNow, !hasInterrupted else {
                return nil
            }
            hasInterrupted = true
            return notice
        case (.participant, .unchecked, _), (.participant, .flagged, nil):
            notices.insert(.unchecked)
        case (.participant, .clear, _), (.assistant, _, _):
            // That one message is fine says nothing about another one nobody could check, so its notice stays.
            break
        }
        return nil
    }

    /// Brings back what the server has flagged the chat for, except what the participant put away.
    public mutating func restore(_ categories: Set<ChatSafetyCategory>) {
        notices.formUnion(Set(categories.map(Notice.init)).subtracting(dismissed))
    }

    public mutating func dismiss(_ notice: Notice) {
        guard notice.isDismissible else {
            return
        }
        notices.remove(notice)
        dismissed.insert(notice)
    }
}
