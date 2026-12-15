//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import Testing


struct EnrollmentCodeTests {
    @Test(arguments: [
        ("abcd-1234", "ABCD1234"),
        ("  Ab Cd 12 ", "ABCD12"),
        ("XY7K", "XY7K")
    ])
    func normalizesLikeTheServer(input: String, normalized: String) {
        #expect(EnrollmentCode(input)?.normalized == normalized)
    }

    @Test(arguments: ["", "AB1", "ABCD_1234", "ÄBCD1234", String(repeating: "A", count: 33)])
    func rejectsWhatCannotBeACode(input: String) {
        #expect(EnrollmentCode(input) == nil)
    }
}
