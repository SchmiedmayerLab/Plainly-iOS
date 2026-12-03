//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import XCTest
import XCTestExtensions


@MainActor
final class QuestionnaireTests: XCTestCase, Sendable {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    func testSpineAIQuestionnaireLoadsAfterFreshInstallAndRelaunch() {
        let app = makeApp()

        app.launch()
        assertQuestionnaireLoads(in: app)

        app.terminate()
        app.launch()
        assertQuestionnaireLoads(in: app)
    }

    func testSpineAIQuestionnairePreservesWindowOrientation() {
        let app = makeApp()
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(app.buttons["Start Questionnaire"].waitForExistence(timeout: 15))
        let initial = window.frame
        XCTAssertFalse(initial.isEmpty)
        let isWide = initial.width > initial.height
        XCTContext.runActivity(named: "Open questionnaire in \(isWide ? "wide" : "portrait or square") window \(initial.size)") { _ in
            assertQuestionnaireLoads(in: app)
            let presented = window.frame
            XCTAssertFalse(presented.isEmpty)
            XCTAssertEqual(presented.width > presented.height, isWide, "Window changed from \(initial) to \(presented).")
            attachScreen(for: window, named: "Questionnaire")
        }
    }

    func testSpineAIQuestionnaireOpensAfterDeviceRotation() throws {
        let screens = XCUIScreen.screens.count
        try XCTSkipUnless(
            screens == 1,
            "XCTest reports \(screens) displays. The window-orientation test covers the active display in its current pose."
        )
        let app = makeApp()
        let previousOrientation = XCUIDevice.shared.orientation
        addTeardownBlock { @MainActor in
            XCUIDevice.shared.orientation = previousOrientation
        }
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        let window = app.windows.firstMatch
        XCTAssertTrue(app.buttons["Start Questionnaire"].waitForExistence(timeout: 15))
        XCTAssertTrue(
            waitUntil(timeout: 10) { window.frame.height > window.frame.width },
            "Expected a portrait window before rotation: \(window.frame)"
        )
        let portrait = window.frame
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(waitUntil(timeout: 10) {
            let landscape = window.frame
            return landscape.width > landscape.height && landscape.width > portrait.width && landscape.height < portrait.height
        }, "Expected rotation to change the window bounds from \(portrait) to landscape: \(window.frame)")
        assertQuestionnaireLoads(in: app)
        XCTAssertGreaterThan(window.frame.width, window.frame.height)
        attachScreen(for: window, named: "Questionnaire after device rotation")
    }

    private func makeApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--resetPreferences",
            "--skipOnboarding",
            "--mode",
            "study:edu.stanford.plainly.spineAI",
            "--disableFirebase",
            "--disableHealthRecords"
        ]
        return app
    }

    private func assertQuestionnaireLoads(in app: XCUIApplication, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts["SpineAI"].waitForExistence(timeout: 10), line: line)
        let startQuestionnaire = app.buttons["Start Questionnaire"]
        XCTAssertTrue(startQuestionnaire.waitForExistence(timeout: 5), line: line)
        startQuestionnaire.tap()

        let loadingIndicator = app.descendants(matching: .any)["QuestionnaireLoadingIndicator"]
        let firstQuestion = app.staticTexts["Which option best describes your primary symptom?"]
        XCTAssertTrue(
            loadingIndicator.waitForExistence(timeout: 1) || firstQuestion.waitForExistence(timeout: 1),
            "The questionnaire presented a blank screen instead of loading feedback or content.",
            line: line
        )
        XCTAssertTrue(
            firstQuestion.waitForExistence(timeout: 5),
            "The SpineAI questionnaire did not finish loading.",
            line: line
        )
    }
}
