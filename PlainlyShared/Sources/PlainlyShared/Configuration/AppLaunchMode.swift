//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
/// How the app starts, as its configuration file or the `--mode` launch argument says.
public enum AppLaunchMode: Equatable, Sendable {
    /// The participant joins a study at the end of the onboarding, with an enrollment code or the study's QR code.
    case join
    /// Every launch is for one study: a single-session study opens right away, and a longitudinal one is joined at
    /// the end of the onboarding, which then takes no code to any other study.
    case study(id: String)
}


extension AppLaunchMode: RawRepresentable, Codable {
    /// `study` and `study:<id>`, the values configuration files and launch arguments have always used.
    public var rawValue: String {
        switch self {
        case .join:
            "study"
        case .study(let id):
            "study:\(id)"
        }
    }

    public init?(rawValue: String) {
        let studyPrefix = "study:"
        if rawValue == "study" {
            self = .join
        } else if rawValue.hasPrefix(studyPrefix), rawValue.count > studyPrefix.count {
            self = .study(id: String(rawValue.dropFirst(studyPrefix.count)))
        } else {
            return nil
        }
    }
}
