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
    /// What the participant was already shown right away since they opened the chat.
    private var shown: Set<Notice> = []

    /// The notices to show, the most urgent first.
    public var active: [Notice] {
        Notice.allCases.filter(notices.contains)
    }

    public init() {}

    /// Takes a verdict into account.
    ///
    /// - returns: The notice to bring to the participant's attention right away, if there is one. Each comes up once
    ///     while a chat is open, so a conversation about it is not interrupted again with every message.
    public mutating func apply(_ verdict: ChatSafetyVerdict) -> Notice? {
        switch (verdict.source, verdict.result, verdict.category) {
        case (_, .flagged, let category?):
            let notice = Notice(category)
            notices.insert(notice)
            dismissed.remove(notice)
            return notice.needsAttentionNow && shown.insert(notice).inserted ? notice : nil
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

    /// Starts over with what is brought to the participant's attention, because they opened the chat again.
    public mutating func reopen() {
        shown = []
    }

    public mutating func dismiss(_ notice: Notice) {
        guard notice.isDismissible else {
            return
        }
        notices.remove(notice)
        dismissed.insert(notice)
    }
}
