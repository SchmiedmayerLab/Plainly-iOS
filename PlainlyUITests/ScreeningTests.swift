//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import XCTest
import XCTestExtensions
import XCTGroveQuestionnaire


/// The SpineAI intake stops the study on a new, unevaluated cauda equina symptom, for as long as the session lasts.
final class ScreeningTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    @MainActor
    func testSymptomNeedingAttentionStopsTheSession() throws {
        let app = makeApp(startingFresh: true)
        app.launch()

        let startQuestionnaire = app.buttons["Start Questionnaire"]
        XCTAssertTrue(startQuestionnaire.waitForExistence(timeout: 10))
        startQuestionnaire.tap()

        // The page carries the questionnaire's name; the group's name is its caption.
        let questionnaire = QuestionnaireSheetNavigator(app)
        XCTAssertTrue(questionnaire.waitUntilTitled("SpineAI Questionnaire", timeout: 30))
        XCTAssertTrue(app.staticTexts["Triage Questions"].waitForExistence(timeout: 5))
        questionnaire.question("1.1").select("Low back pain only")
        questionnaire.question("1.2").select("Less than 6 weeks")
        questionnaire.question("1.3").select("No")
        questionnaire.question("1.4").select("No")
        questionnaire.question("1.5").select("No")
        questionnaire.question("1.6").select("Loss of bladder or bowel control")
        // The symptom alone is no stop: it is new, came with new severe pain, and has not been evaluated.
        questionnaire.question("1.6a").select("Yes")
        questionnaire.question("1.6b").select("Yes")
        questionnaire.question("1.6c").select("No")
        questionnaire.question("1.7").select("None / not sure")
        questionnaire.question("1.9").select("No")
        questionnaire.advance()

        // The questionnaire ends on the attention page; nothing after it is asked.
        XCTAssertTrue(app.staticTexts["Please Have Your Symptoms Checked"].waitForExistence(timeout: 10))
        questionnaire.question("5.2").select("I have read this")
        questionnaire.submit()

        assertStopPage(in: app)

        // A single session ends with the app: the next launch is the next person's, and starts at the questionnaire.
        let relaunched = makeApp(startingFresh: false)
        relaunched.launch()
        XCTAssertTrue(relaunched.buttons["Start Questionnaire"].waitForExistence(timeout: 10))
        XCTAssertFalse(relaunched.staticTexts["Please Have Your Symptoms Checked"].exists)
    }

    @MainActor
    private func assertStopPage(in app: XCUIApplication, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts["Please Have Your Symptoms Checked"].waitForExistence(timeout: 10), line: line)
        XCTAssertTrue(app.buttons["Call the Spine Center"].waitForExistence(timeout: 5), line: line)
        XCTAssertTrue(app.buttons["Find Emergency Care Nearby"].exists, line: line)
        XCTAssertFalse(app.buttons["Start Questionnaire"].exists, "the study must not go on", line: line)
        XCTAssertFalse(app.buttons["Start Session"].exists, "the chat must stay closed", line: line)
    }

    private func makeApp(startingFresh: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--skipOnboarding",
            "--mode",
            "study:edu.stanford.plainly.spineAI",
            "--disableFirebase",
            "--disableHealthRecords"
        ]
        if startingFresh {
            app.launchArguments.append("--resetPreferences")
        }
        return app
    }
}
