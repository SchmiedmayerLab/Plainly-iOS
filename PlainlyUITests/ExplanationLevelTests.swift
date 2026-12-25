//
// This source file is part of the Plainly based on the Stanford Spezi Template Application project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import UIKit
import XCTest


/// Runs through the Firebase emulators like the end-to-end tests: a chat cannot open without a backend.
/// SpineAI's questionnaire is skipped by flag; it is covered by the questionnaire tests.
@MainActor
final class ExplanationLevelUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PLAINLY_RUN_FIREBASE_E2E"] == "1",
            "Run through scripts/run-firebase-e2e.sh so the Firebase emulators are available."
        )
    }

    func testTheStudyThatMeasuresComprehensionOffersTheControl() throws {
        let app = launchApp(study: "edu.stanford.plainly.spineAI", contentSize: .large)
        openLevelPicker(in: app)

        // The study pre-selects a level, so opting in lands on a choice rather than on nothing.
        let balanced = app.buttons["Balanced"]
        XCTAssertTrue(balanced.waitForExistence(timeout: 5), "Opting in did not reveal the level options.")
        XCTAssertTrue(balanced.isSelected, "The sheet ignored the level the study pre-selects.")
        app.buttons["Detailed"].tap()
        XCTAssertTrue(app.buttons["Detailed"].isSelected, "Choosing a level did not take effect.")

        confirmLevel(in: app)
    }

    func testClosingExplanationDetailKeepsTaskInstructionsAndDraft() throws {
        let app = launchApp(study: "edu.stanford.plainly.spineAI")
        try XCTSkipUnless(app.windows.firstMatch.horizontalSizeClass == .regular, "The instructions pane needs a regular-width window.")
        openChat(in: app)

        let draft = "I would like to ask about the report."
        let message = app.textFields["Message Input Textfield"]
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        message.tap()
        message.typeText(draft)
        tapToolbarButton("View Instructions", in: app)
        let hide = app.buttons["CloseTaskInstructions"]
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        tapToolbarButton("Explanation Detail", in: app)
        XCTAssertTrue(app.switches["Set the level of detail"].waitForExistence(timeout: 5))
        confirmLevel(in: app)
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        attachScreen(for: app.windows.firstMatch, named: "Task instructions after Explanation Detail")
        XCTAssertEqual(hide.label, "Hide Instructions")
        XCTAssertTrue(message.isHittable)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Ask SpineAI to explain")).firstMatch.exists)
        XCTAssertEqual(message.value as? String, draft)
        XCTAssertTrue(app.buttons["Send Message"].isEnabled)
    }

    func testExplanationMenuAtLargestAccessibilitySize() {
        let app = launchApp(study: "edu.stanford.plainly.spineAI", contentSize: .accessibilityExtraExtraExtraLarge)
        openLevelPicker(in: app)
        let scroll = app.scrollViews.containing(.switch, identifier: "Set the level of detail").firstMatch
        XCTAssertTrue(scroll.waitForExistence(timeout: 5))
        let picker = scroll.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value == %@", "Explanation Detail", "Balanced")).firstMatch
        for _ in 0..<5 where !picker.isHittable {
            scroll.swipeUp()
        }
        XCTAssertTrue(picker.isHittable)
        picker.tap()
        let detailed = app.buttons["Detailed"]
        XCTAssertTrue(detailed.waitForExistence(timeout: 5))
        XCTAssertTrue(detailed.isHittable)
        detailed.tap()
        attachScreen(for: app.windows.firstMatch, named: "Explanation detail at the largest text size")
        let explainer = app.staticTexts["The clinical terms and the numbers behind them."]
        XCTAssertTrue(explainer.waitForExistence(timeout: 5))
        let viewport = scroll.frame.intersection(app.frame)
        let initialFrame = explainer.frame
        if initialFrame.maxY > viewport.maxY {
            let introduction = app.staticTexts["Off, answers follow the study's own style. On, you choose how much detail they carry."]
            let start = introduction.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
            let end = start.withOffset(CGVector(dx: 0, dy: viewport.maxY - initialFrame.maxY - 32))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(explainer.isHittable)
        XCTAssertTrue(viewport.contains(explainer.frame), "Explanation moved from \(initialFrame) to \(explainer.frame) in \(viewport).")
        attachScreen(for: app.windows.firstMatch, named: "Detailed explanation after scrolling")
        confirmLevel(in: app)
    }

    func testAStudyWithoutTheSettingDoesNotShowTheControl() throws {
        let app = launchApp(study: "edu.stanford.plainly.languageStudy")
        openChat(in: app)
        XCTAssertTrue(
            app.buttons["View Instructions"].waitForExistence(timeout: 10),
            "The chat did not open, so the missing control proves nothing."
        )
        XCTAssertFalse(
            app.buttons["Explanation Detail"].exists,
            "A study that does not configure the control still showed it."
        )
    }

    private func launchApp(study: String, contentSize: UIContentSizeCategory = .large) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--resetPreferences",
            "--skipOnboarding",
            "--skipInitialQuestionnaire",
            "--mode",
            "study:\(study)",
            "--useFirebaseEmulator",
            "--resetFirebaseAccount",
            "--disableHealthRecords",
            "--firebaseMockScenario",
            "incrementalResponseState",
            "-UIPreferredContentSizeCategoryName",
            contentSize.rawValue
        ]
        app.launch()
        return app
    }

    private func openChat(in app: XCUIApplication, line: UInt = #line) {
        let startSession = app.buttons["Start Session"]
        XCTAssertTrue(startSession.waitForExistence(timeout: 15), "The study did not offer to start a session.", line: line)
        startSession.tap()
        let closeInstructions = app.buttons["CloseTaskInstructions"]
        if closeInstructions.waitForExistence(timeout: 5) {
            closeInstructions.tap()
            XCTAssertTrue(closeInstructions.waitForNonExistence(timeout: 5), line: line)
        }
    }

    private func openLevelPicker(in app: XCUIApplication) {
        openChat(in: app)
        tapToolbarButton("Explanation Detail", in: app)
        let toggle = app.switches["Set the level of detail"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Balanced"].exists)
        if toggle.switches.firstMatch.exists {
            toggle.switches.firstMatch.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        }
    }


    private func tapToolbarButton(_ label: String, in app: XCUIApplication) {
        let control = app.buttons[label]
        if !control.waitForExistence(timeout: 5) || !control.isHittable {
            let overflow = app.buttons["More"]
            XCTAssertTrue(overflow.waitForExistence(timeout: 5))
            overflow.tap()
        }
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        XCTAssertTrue(control.isHittable)
        control.tap()
    }

    private func confirmLevel(in app: XCUIApplication) {
        let confirm = app.buttons["ExplanationLevelConfirm"]
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
    }
}
