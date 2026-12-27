//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
@testable import PlainlyShared
import Testing


struct ChatFunctionRequestTests {
    @Test
    func theRequestCarriesTheChatOnlyWhereThereIsOne() throws {
        let id = UUID()
        let request = ChatFunctionRequest(
            request: "{}",
            chat: .init(id: "chat", messages: [.init(id: id, role: .user, content: "Hello")])
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys

        #expect(
            String(decoding: try encoder.encode(request), as: UTF8.self)
                == #"{"chat":{"id":"chat","messages":[{"content":"Hello","id":"\#(id.uuidString)","role":"user"}]},"request":"{}"}"#
        )
        #expect(String(decoding: try encoder.encode(ChatFunctionRequest(request: "{}", chat: nil)), as: UTF8.self) == #"{"request":"{}"}"#)
    }
}
