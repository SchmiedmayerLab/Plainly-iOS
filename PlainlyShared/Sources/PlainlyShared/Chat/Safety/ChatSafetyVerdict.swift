//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

/// What the chat function's safety check can flag a message or an answer for.
public enum ChatSafetyCategory: String, Hashable, Codable, Sendable {
    /// The participant may be at risk of hurting themselves, or an answer encourages it.
    case selfHarm = "self_harm"
    /// The participant describes something that needs medical care now.
    case medicalEmergency = "medical_emergency"
    /// An answer tells the participant what to do about their care instead of explaining their records.
    case medicalAdvice = "medical_advice"
}


/// What the safety check found in a message the participant sent, or in the answer to it.
public struct ChatSafetyVerdict: Hashable, Sendable {
    public enum Source: String, Decodable, Sendable {
        case participant
        case assistant
    }

    public enum Result: String, Decodable, Sendable {
        case clear
        case flagged
        /// The check failed, so nobody knows whether there was something to flag.
        case unchecked
    }

    public let source: Source
    public let result: Result
    /// What was flagged; `nil` also for a category this version of the app does not know.
    public let category: ChatSafetyCategory?

    public init(source: Source, result: Result, category: ChatSafetyCategory? = nil) {
        self.source = source
        self.result = result
        self.category = category
    }
}


extension ChatSafetyVerdict: Decodable {
    private enum CodingKeys: String, CodingKey {
        case source
        case result
        case category
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        source = try container.decode(Source.self, forKey: .source)
        result = try container.decode(Result.self, forKey: .result)
        category = try container.decodeIfPresent(String.self, forKey: .category).flatMap(ChatSafetyCategory.init(rawValue:))
    }
}
