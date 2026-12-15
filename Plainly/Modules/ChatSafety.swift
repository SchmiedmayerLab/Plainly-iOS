//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Grove
import Observation
import PlainlyShared


/// What the server's safety check found in the participant's chats, and the help they are offered because of it.
///
/// The chat function has every message and answer checked, and reports verdicts next to the answer's own events, see
/// ``FirebaseChatInterceptor``. They are kept per chat, since a verdict can arrive after the participant left it.
@MainActor
@Observable
final class ChatSafety: Module, EnvironmentAccessible, Sendable {
    /// The chat the participant has open, or had open last.
    private(set) var chatId: String?
    private var noticesByChat: [String: ChatSafetyNotices] = [:]
    /// The notice whose help covers the screen, put up by a verdict or by the participant.
    var presentedNotice: ChatSafetyNotices.Notice?

    /// Whether the participant may need help and has to be able to get it, whatever else the app shows.
    ///
    /// Any chat counts, since a verdict can arrive once the participant has moved on to another one.
    var offersHelp: Bool {
        noticesByChat.values.contains { $0.active.contains(where: \.offersHelp) }
    }

    /// Makes `chatId` the chat that new messages belong to.
    func open(chatId: String) {
        self.chatId = chatId
        noticesByChat[chatId]?.reopen()
    }

    func notices(inChat chatId: String) -> [ChatSafetyNotices.Notice] {
        noticesByChat[chatId]?.active ?? []
    }

    func apply(_ verdict: ChatSafetyVerdict, toChat chatId: String) {
        if let notice = noticesByChat[chatId, default: .init()].apply(verdict) {
            presentedNotice = notice
        }
    }

    /// Offers again what the server has flagged a chat for, e.g. when it is picked up after a relaunch.
    func restore(_ categories: Set<ChatSafetyCategory>, inChat chatId: String) {
        guard !categories.isEmpty else {
            return
        }
        noticesByChat[chatId, default: .init()].restore(categories)
    }

    /// Forgets every chat, because their participant left the study and someone else may join one next.
    func reset() {
        chatId = nil
        noticesByChat = [:]
        presentedNotice = nil
    }

    func dismiss(_ notice: ChatSafetyNotices.Notice, inChat chatId: String) {
        noticesByChat[chatId]?.dismiss(notice)
    }
}
