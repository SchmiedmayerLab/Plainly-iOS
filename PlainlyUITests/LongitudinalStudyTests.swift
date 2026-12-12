//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import XCTest
import XCTestExtensions


/// Walks a participant through a longitudinal study against the Firebase emulators: joining with a code, signing the
/// consent, answering the baseline survey, chatting, and finding the chat again after a relaunch.
@MainActor
final class LongitudinalStudyTests: XCTestCase, Sendable {
    private static let studyId = "edu.stanford.plainly.longitudinalDemo"
    private static let userMessage = "What does my latest lab result mean?"

    private var expectedResponse: String {
        ProcessInfo.processInfo.environment["PLAINLY_MOCK_CHAT_RESPONSE"] ?? "Plainly Firebase end-to-end response."
    }

    /// Creates a single-use code in the Firestore emulator, which accepts any write from its owner token.
    private static func createEnrollmentCode() async throws -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<8).compactMap { _ in alphabet.randomElement() })
        let host = ProcessInfo.processInfo.environment["FIRESTORE_EMULATOR_HOST"] ?? "127.0.0.1:8080"
        let url = try XCTUnwrap(URL(
            string: "http://\(host)/v1/projects/demo-plainly/databases/(default)/documents/enrollmentCodes?documentId=\(code)"
        ))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": [
                "studyId": ["stringValue": studyId],
                "participantId": ["stringValue": "ui-test"],
                "maxUses": ["integerValue": "1"],
                "useCount": ["integerValue": "0"]
            ]
        ])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, "The Firestore emulator did not take the enrollment code.")
        return code
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PLAINLY_RUN_FIREBASE_E2E"] == "1",
            "Run through scripts/run-firebase-e2e.sh so the Firebase emulators are available."
        )
    }

    func testEnrollConsentSurveyAndChatAcrossLaunches() async throws {
        let code = try await Self.createEnrollmentCode()

        let app = XCUIApplication()
        app.launchArguments = [
            "--resetPreferences", "--showOnboarding", "--mode", "study", "--useFirebaseEmulator", "--resetFirebaseAccount",
            "--disableHealthRecords"
        ]
        app.launch()

        XCTAssertTrue(app.buttons["Learn More"].waitForExistence(timeout: 10))
        app.buttons["Learn More"].tap()
        XCTAssertTrue(app.buttons["I Agree"].waitForExistence(timeout: 5))
        app.buttons["I Agree"].tap()
        completeHealthRecordsStep(in: app)

        // The code decides the mode: this one belongs to a longitudinal study, so its consent comes next.
        XCTAssertTrue(app.staticTexts["Join a Study"].waitForExistence(timeout: 5))
        let codeField = app.textFields["EnrollmentCodeField"]
        XCTAssertTrue(codeField.waitForExistence(timeout: 5))
        try codeField.enter(value: code.lowercased(), options: [.disableKeyboardDismiss])
        app.buttons["Continue"].tap()

        try signConsent(in: app)

        // The mandatory baseline survey waits as a card until the participant opens it, and keeps chats closed until then.
        let newChat = app.buttons["NewChatButton"]
        let baselineCard = app.buttons["Survey-baseline-0"]
        XCTAssertTrue(baselineCard.waitForExistence(timeout: 20), "The baseline survey's card is missing.")
        XCTAssertFalse(confidentOption(in: app).exists, "The baseline survey opened on its own.")
        XCTAssertFalse(newChat.isEnabled, "A chat can start before the required baseline survey is answered.")
        baselineCard.tap()
        try answerBaselineSurvey(in: app)

        XCTAssertTrue(newChat.wait(for: \.isEnabled, toEqual: true, timeout: 20), "Answering the baseline did not open the chats.")
        newChat.tap()
        try sendMessage(in: app)
        XCTAssertTrue(
            app.staticTexts[expectedResponse].waitForExistence(timeout: 30),
            "The chat's answer did not appear."
        )

        app.navigationBars.buttons.element(boundBy: 0).tap()
        let chatRow = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", Self.userMessage)).firstMatch
        XCTAssertTrue(chatRow.waitForExistence(timeout: 10), "The new chat is missing from the list.")

        // The same anonymous account comes back, and with it the enrollment and the chat the server holds.
        app.terminate()
        app.launchArguments = [
            "--skipOnboarding", "--mode", "study", "--useFirebaseEmulator", "--disableHealthRecords"
        ]
        app.launch()
        XCTAssertTrue(chatRow.waitForExistence(timeout: 20), "The chat did not survive the relaunch.")
        XCTAssertFalse(app.buttons["Survey-baseline-0"].exists, "The answered baseline survey is due again.")
        chatRow.tap()
        XCTAssertTrue(app.staticTexts[Self.userMessage].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts[expectedResponse].waitForExistence(timeout: 10))
    }

    private func signConsent(in app: XCUIApplication) throws {
        let agree = app.switches["ConsentForm:agree"].firstMatch
        XCTAssertTrue(agree.waitForExistence(timeout: 15), "The study's consent form did not appear.")
        // An element tap scrolls the toggle into view first, which a coordinate tap would not.
        agree.tap()
        let agreed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: agree)
        XCTAssertEqual(XCTWaiter.wait(for: [agreed], timeout: 5), .completed, "The consent toggle did not switch on.")
        for (component, name) in zip(["first", "last"], ["Leland", "Stanford"]) {
            let field = app.textFields["Enter your \(component) name…"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            try field.enter(value: name)
        }
        let signature = app.scrollViews["ConsentForm:participant"]
        XCTAssertTrue(signature.waitForExistence(timeout: 5))
        // With the keyboard up, the floating consent button sits over the canvas and takes the stroke; the eraser only
        // appears once a stroke counts.
        for _ in 0..<3 where !app.buttons["Clear"].exists {
            let keyboard = app.keyboards.firstMatch
            if keyboard.exists {
                keyboard.buttons["Return"].tap()
                _ = keyboard.waitForNonExistence(timeout: 3)
            }
            signature.swipeRight()
            _ = app.buttons["Clear"].waitForExistence(timeout: 2)
        }
        XCTAssertTrue(app.buttons["Clear"].exists, "The signature did not register.")
        app.buttons["I Consent"].tap()
    }

    private func completeHealthRecordsStep(in app: XCUIApplication) {
        XCTAssertTrue(app.staticTexts["Health Records Access"].waitForExistence(timeout: 10), "The disclaimer did not lead to health records.")
        app.buttons["Continue"].tap()
        let healthSheet = app.navigationBars["HealthUI.ClinicalAuthorizationAccountsIntroView"]
        if healthSheet.waitForExistence(timeout: 5) {
            healthSheet.buttons["Cancel"].tap()
        }
        XCTAssertTrue(app.staticTexts["Health Records Access"].waitForNonExistence(timeout: 10))
    }

    private func answerBaselineSurvey(in app: XCUIApplication) throws {
        let option = confidentOption(in: app)
        XCTAssertTrue(option.waitForExistence(timeout: 10), "Tapping the card did not open the baseline survey.")
        option.tap()
        let submit = app.buttons["Submit"]
        XCTAssertTrue(submit.waitForExistence(timeout: 5))
        submit.tap()
        XCTAssertTrue(submit.waitForNonExistence(timeout: 15), "The baseline survey did not close.")
    }

    private func confidentOption(in app: XCUIApplication) -> XCUIElement {
        app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Very confident")).firstMatch
    }

    private func sendMessage(in app: XCUIApplication) throws {
        let messageField = app.textFields["Message Input Textfield"]
        XCTAssertTrue(messageField.waitForExistence(timeout: 15))
        try messageField.enter(value: Self.userMessage, options: [.disableKeyboardDismiss])
        let send = app.buttons["Send Message"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        send.tap()
        XCTAssertTrue(app.staticTexts[Self.userMessage].waitForExistence(timeout: 5))
    }
}
