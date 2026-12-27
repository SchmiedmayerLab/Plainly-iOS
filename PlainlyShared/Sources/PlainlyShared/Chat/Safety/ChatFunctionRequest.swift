//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

public import Foundation


/// What the app sends the chat function: the Responses API request, and the chat it belongs to.
///
/// A continued conversation lives with the provider, and its requests carry only what is new. The chat tells the safety
/// check what a message refers to, and the study team which chat was flagged.
public struct ChatFunctionRequest: Hashable, Encodable, Sendable {
    public struct Chat: Hashable, Encodable, Sendable {
        /// The id a longitudinal study stores the chat under, or the one a single session's report names.
        public let id: String
        /// The latest messages as the participant sees them, oldest first, including the one to answer.
        public let messages: [Message]

        public init(id: String, messages: [Message]) {
            self.id = id
            self.messages = messages
        }
    }

    public struct Message: Hashable, Encodable, Sendable {
        public enum Role: String, Encodable, Sendable {
            case user
            case assistant
        }

        public let id: String
        public let role: Role
        public let content: String

        public init(id: UUID, role: Role, content: String) {
            self.id = id.uuidString
            self.role = role
            self.content = content
        }
    }

    /// The request body as the OpenAI client built it.
    public let request: String
    /// `nil` for the summaries the app requests in the background, which belong to no chat.
    public let chat: Chat?

    public init(request: String, chat: Chat?) {
        self.request = request
        self.chat = chat
    }
}
