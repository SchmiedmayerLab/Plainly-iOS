//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation


/// A code a participant types to join a study.
///
/// Codes are validated by the `lookupEnrollmentCode` and `enrollInStudy` Firebase functions, which normalize them
/// the same way: case, spaces and dashes do not matter, so `abcd-1234` and `ABCD1234` are the same code.
public struct EnrollmentCode: Hashable, Sendable, CustomStringConvertible {
    /// The code in the form the server stores it under.
    public let normalized: String

    public var description: String {
        normalized
    }

    /// Normalizes what the participant typed, or fails if it cannot be a code at all.
    ///
    /// Checked on the device only to answer a typo right away; the server decides whether the code exists.
    public init?(_ input: String) {
        let normalized = String(
            input
                .uppercased()
                .unicodeScalars
                .filter { !CharacterSet.whitespacesAndNewlines.contains($0) && $0 != "-" }
                .map(Character.init)
        )
        let isValid = (4...32).contains(normalized.count)
            && normalized.unicodeScalars.allSatisfy { ("A"..."Z").contains($0) || ("0"..."9").contains($0) }
        guard isValid else {
            return nil
        }
        self.normalized = normalized
    }
}
