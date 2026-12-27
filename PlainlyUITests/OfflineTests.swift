//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import XCTest


/// Plainly needs the internet for everything, so while offline it covers the whole app, its sheets included.
@MainActor
final class OfflineTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    func testOfflineNoticeCoversTheOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["--resetPreferences", "--showOnboarding", "--simulateOffline", "--mode", "study", "--disableFirebase"]
        app.launch()

        XCTAssertTrue(app.staticTexts["No Internet Connection"].waitForExistence(timeout: 10), "The offline notice did not appear.")
        // The onboarding sheet is still there, under the notice, and out of reach.
        XCTAssertTrue(app.buttons["Learn More"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Learn More"].isHittable, "The onboarding can be used while offline.")
    }
}
