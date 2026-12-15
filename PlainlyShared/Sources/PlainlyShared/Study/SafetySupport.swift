//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

public import Foundation


extension Study {
    /// Whom participants are sent to when the safety check flags their chat.
    ///
    /// - Important: A placeholder until clinicians and the IRB have reviewed the contacts and the texts around them.
    public struct SafetySupport: Hashable, Sendable {
        /// A service for people in a mental health crisis, which takes calls and text messages.
        public struct CrisisLine: Hashable, Sendable {
            public let name: String
            /// The number as participants read it, which is also the one to dial and to text.
            public let phoneNumber: String

            public var phoneURL: URL? {
                URL(string: "tel:" + phoneNumber.filter(\.isNumber))
            }

            public var textMessageURL: URL? {
                URL(string: "sms:" + phoneNumber.filter(\.isNumber))
            }

            public init(name: String, phoneNumber: String) {
                self.name = name
                self.phoneNumber = phoneNumber
            }
        }

        /// The 988 Lifeline and 911.
        public static let unitedStates = Self(
            crisisLine: CrisisLine(name: "988 Suicide & Crisis Lifeline", phoneNumber: "988"),
            emergencyNumber: "911"
        )

        public let crisisLine: CrisisLine
        public let emergencyNumber: String

        public var emergencyURL: URL? {
            URL(string: "tel:" + emergencyNumber.filter(\.isNumber))
        }

        public init(crisisLine: CrisisLine, emergencyNumber: String) {
            self.crisisLine = crisisLine
            self.emergencyNumber = emergencyNumber
        }
    }
}
