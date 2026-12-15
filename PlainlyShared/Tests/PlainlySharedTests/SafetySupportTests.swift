//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

@testable import PlainlyShared
import Testing


struct SafetySupportTests {
    /// The numbers participants would call in a crisis, pinned so that no refactoring changes them unnoticed.
    @Test
    func theDefaultContactsAreTheUnitedStatesOnes() throws {
        let support = Study.SafetySupport.unitedStates

        #expect(support.crisisLine.phoneURL?.absoluteString == "tel:988")
        #expect(support.crisisLine.textMessageURL?.absoluteString == "sms:988")
        #expect(support.emergencyURL?.absoluteString == "tel:911")
    }
}
