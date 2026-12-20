//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import UIKit
import XCTest
import XCTestExtensions


/// A task's questions stand between the participant and the next task, however they leave the survey sheet.
///
/// Runs through the Firebase emulators like the end-to-end tests: a chat cannot open without a backend.
@MainActor
final class StudySurveyTests: XCTestCase {
    private static let firstTaskQuestion = "How clear and understandable was the summary provided by the app?"
    private static let secondTaskInstructions = "Ask a clarifying question about the most recent diagnosis from your last medical visit."

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PLAINLY_RUN_FIREBASE_E2E"] == "1",
            "Run through scripts/run-firebase-e2e.sh so the Firebase emulators are available."
        )
    }

    /// Closing the survey and tapping Next Task used to move on to the next task without any answers, and past the
    /// last task it uploaded the report without them.
    func testClosingTheSurveyDoesNotSkipTheTask() {
        let app = launchApp()
        openFirstTaskChat(in: app)

        let nextTask = app.buttons["Proceed to the next task"]
        XCTAssertTrue(nextTask.waitForExistence(timeout: 10))
        nextTask.tap()
        let question = app.staticTexts[Self.firstTaskQuestion]
        XCTAssertTrue(question.waitForExistence(timeout: 10), "Next Task did not present the task's questions.")
        attachScreen(for: app.windows.firstMatch, named: "Task survey")

        // Untouched, the questionnaire closes without asking, which is how a participant leaves it in one tap.
        let closeQuestionnaire = app.buttons["CloseQuestionnaire"]
        XCTAssertTrue(closeQuestionnaire.waitForExistence(timeout: 5))
        closeQuestionnaire.tap()
        XCTAssertTrue(question.waitForNonExistence(timeout: 10), "Closing the questionnaire left it on screen.")

        XCTAssertTrue(nextTask.waitForExistence(timeout: 5))
        nextTask.tap()
        XCTAssertFalse(
            app.staticTexts[Self.secondTaskInstructions].waitForExistence(timeout: 5),
            "Next Task moved on to the second task although the first task's questions were never answered."
        )
        XCTAssertTrue(
            question.waitForExistence(timeout: 10),
            "Next Task did not bring back the questions the participant closed without answering."
        )
    }

    func testTaskInstructionsPreserveMessageDraft() throws {
        let app = launchApp()
        startSession(in: app)
        dismissInstructions(in: app)
        let message = app.textFields["Message Input Textfield"]
        let draft = "Will I be able to review this again?"
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        try message.enter(value: draft, options: [.disableKeyboardDismiss])

        let instructions = app.buttons["View Instructions"]
        if !instructions.isHittable {
            app.buttons["More"].tap()
        }
        instructions.tap()
        XCTAssertTrue(app.buttons["CloseTaskInstructions"].waitForExistence(timeout: 5))
        dismissInstructions(in: app)
        XCTAssertEqual(message.value as? String, draft)
        XCTAssertTrue(app.buttons["Send Message"].isEnabled)
    }

    func testVoiceDemoControlsAndTaskInstructions() {
        let app = launchApp(extraArguments: [
            "--interactionMode", "voice", "--voiceDemo",
            "-UIPreferredContentSizeCategoryName", UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        ])
        startSession(in: app)
        dismissInstructions(in: app)

        let microphone = app.buttons["Mute"]
        XCTAssertTrue(microphone.waitForExistence(timeout: 10))
        XCTAssertTrue(microphone.isHittable)
        microphone.tap()
        XCTAssertTrue(app.buttons["Unmute"].waitForExistence(timeout: 5))
        app.buttons["Unmute"].tap()

        let caption = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "MRI report")).firstMatch
        XCTAssertTrue(caption.waitForExistence(timeout: 20))
        attachScreen(for: app.windows.firstMatch, named: "Voice conversation")
        let pause = app.buttons["Voice conversation"]
        XCTAssertTrue(pause.isHittable)
        pause.tap()
        let paused = app.staticTexts["Paused"]
        XCTAssertTrue(paused.waitForExistence(timeout: 5))
        XCTAssertEqual(pause.value as? String, "Paused")
        attachScreen(for: app.windows.firstMatch, named: "Paused voice at the largest text size")
        pause.tap()
        XCTAssertTrue(paused.waitForNonExistence(timeout: 5))
    }

    private func launchApp(extraArguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--resetPreferences",
            "--skipOnboarding",
            "--resetRetainedReports",
            "--mode",
            "study:edu.stanford.plainly.usabilityStudy",
            "--useFirebaseEmulator",
            "--resetFirebaseAccount",
            "--disableHealthRecords",
            "--firebaseMockScenario",
            "incrementalResponseState"
        ] + extraArguments
        app.launch()
        return app
    }

    /// Starts a session and waits for the opening answer, which is all the first task asks for before its questions.
    private func openFirstTaskChat(in app: XCUIApplication) {
        startSession(in: app)
        attachScreen(for: app.windows.firstMatch, named: "Task instructions")
        dismissInstructions(in: app)
        let expectedResponse = ProcessInfo.processInfo.environment["PLAINLY_MOCK_CHAT_RESPONSE"]
            ?? "Plainly Firebase end-to-end response."
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", expectedResponse))
                .firstMatch
                .waitForExistence(timeout: 30),
            "The opening answer did not appear, so the first task cannot be completed."
        )
        attachScreen(for: app.windows.firstMatch, named: "Study chat")
    }

    private func startSession(in app: XCUIApplication) {
        let startSession = app.buttons["Start Session"]
        XCTAssertTrue(startSession.waitForExistence(timeout: 15), "The study did not offer to start a session.")
        startSession.tap()
        XCTAssertTrue(app.staticTexts["Welcome"].waitForExistence(timeout: 30), "The first task's instructions did not appear.")
    }

    private func dismissInstructions(in app: XCUIApplication) {
        let close = app.buttons["CloseTaskInstructions"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        XCTAssertTrue(close.isHittable)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
    }
}
