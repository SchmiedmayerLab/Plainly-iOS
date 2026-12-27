//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

@testable import PlainlyShared
import Testing


struct ChatStreamChunkTests {
    /// The answer's own events reach the OpenAI client byte for byte, whatever they say.
    @Test(arguments: [
        "data: {\"type\":\"response.output_text.delta\",\"delta\":\"plainly.safety\"}\n\n",
        "data: {\"type\": \"response.completed\"}\n\n",
        "data: {\"delta\":\"data: {\\\"type\\\":\\\"plainly.safety\\\"}\"}\n\n",
        ""
    ])
    func theAnswerPassesThrough(chunk: String) {
        #expect(ChatStreamChunk(chunk) == .answer(chunk))
    }

    @Test
    func verdictsAreRead() {
        #expect(
            ChatStreamChunk("data: {\"type\":\"plainly.safety\",\"source\":\"participant\",\"result\":\"flagged\",\"category\":\"self_harm\"}\n\n")
                == .verdict(ChatSafetyVerdict(source: .participant, result: .flagged, category: .selfHarm))
        )
        #expect(
            ChatStreamChunk("data: {\"type\":\"plainly.safety\",\"source\":\"participant\",\"result\":\"clear\"}\n\n")
                == .verdict(ChatSafetyVerdict(source: .participant, result: .clear))
        )
        #expect(ChatStreamChunk("data: {\"type\":\"plainly.answer_finished\"}\n\n") == .answerFinished)
    }

    /// A newer backend can flag for something this version has no name for. It is still a flag.
    @Test
    func aCategoryThisVersionDoesNotKnowStaysAFlag() {
        #expect(
            ChatStreamChunk("data: {\"type\":\"plainly.safety\",\"source\":\"participant\",\"result\":\"flagged\",\"category\":\"abuse\"}\n\n")
                == .verdict(ChatSafetyVerdict(source: .participant, result: .flagged, category: nil))
        )
    }

    /// Plainly's own events never reach the OpenAI client, not even ones this version cannot read.
    @Test(arguments: [
        "data: {\"type\":\"plainly.something_new\"}\n\n",
        "data: {\"type\":\"plainly.safety\",\"source\":\"nurse\",\"result\":\"flagged\"}\n\n",
        "data: {\"type\":\"plainly.safety\"\n\n"
    ])
    func unreadableEventsAreSkipped(chunk: String) {
        #expect(ChatStreamChunk(chunk) == .unknown)
    }
}
