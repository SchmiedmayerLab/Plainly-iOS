//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import Testing


@Suite
struct PlainlySharedTests {
    @Test(arguments: [
        AppLaunchMode.join,
        .study(id: "study")
    ])
    func launchModeRoundTrips(mode: AppLaunchMode) {
        #expect(AppLaunchMode(rawValue: mode.rawValue) == mode)
    }

    /// Configuration files and launch arguments keep the values they always used.
    @Test
    func launchModeReadsItsRawValues() {
        #expect(AppLaunchMode(rawValue: "study") == .join)
        #expect(AppLaunchMode(rawValue: "study:edu.stanford.plainly.spineAI") == .study(id: "edu.stanford.plainly.spineAI"))
        #expect(AppLaunchMode(rawValue: "study:") == nil)
        #expect(AppLaunchMode(rawValue: "test") == nil)
    }
}
