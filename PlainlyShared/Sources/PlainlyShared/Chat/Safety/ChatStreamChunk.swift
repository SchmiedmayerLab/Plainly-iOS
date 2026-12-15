//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

private import Foundation


/// One chunk of the chat function's stream: a piece of the answer, or one of Plainly's own events between them.
public enum ChatStreamChunk: Hashable, Sendable {
    /// A server-sent event of the Responses API, to be passed on as it is.
    case answer(String)
    /// The answer is complete, and only verdicts can follow.
    case answerFinished
    case verdict(ChatSafetyVerdict)
    /// An event of Plainly's own that this version of the app cannot read.
    case unknown

    private struct Event: Decodable {
        let type: String
    }

    /// Every event of Plainly's own begins like this, so an answer's many chunks need no decoding to be told apart.
    private static let eventPrefix = "data: {\"type\":\"plainly."

    public init(_ chunk: String) {
        guard chunk.hasPrefix(Self.eventPrefix) else {
            self = .answer(chunk)
            return
        }
        let data = Data(chunk.dropFirst("data: ".count).utf8)
        switch try? JSONDecoder().decode(Event.self, from: data).type {
        case "plainly.safety":
            self = (try? JSONDecoder().decode(ChatSafetyVerdict.self, from: data)).map(Self.verdict) ?? .unknown
        case "plainly.answer_finished":
            self = .answerFinished
        default:
            self = .unknown
        }
    }
}
