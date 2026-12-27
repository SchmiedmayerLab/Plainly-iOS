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


/// Walks a participant through a longitudinal study against the Firebase emulators: joining with a code or a QR code,
/// signing the consent, answering the baseline survey, chatting, finding the chat again after a relaunch, and the
/// study's end.
@MainActor
final class LongitudinalStudyTests: XCTestCase, Sendable { // swiftlint:disable:this type_body_length
    private static let studyId = "edu.stanford.plainly.longitudinalDemo"
    private static let otherStudyId = "edu.stanford.plainly.dailyCheckInDemo"
    private static let singleSessionStudyId = "edu.stanford.plainly.usabilityStudy"
    private static let userMessage = "What does my latest lab result mean?"

    private static var firestoreDocuments: String {
        let host = ProcessInfo.processInfo.environment["FIRESTORE_EMULATOR_HOST"] ?? "127.0.0.1:8080"
        return "http://\(host)/v1/projects/demo-plainly/databases/(default)/documents"
    }

    private var expectedResponse: String {
        ProcessInfo.processInfo.environment["PLAINLY_MOCK_CHAT_RESPONSE"] ?? "Plainly Firebase end-to-end response."
    }

    /// Creates a single-use code in the Firestore emulator, which accepts any write from its owner token.
    private static func createEnrollmentCode(participantId: String, to studyId: String = studyId) async throws -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let code = String((0..<8).compactMap { _ in alphabet.randomElement() })
        let url = try XCTUnwrap(URL(string: "\(firestoreDocuments)/enrollmentCodes?documentId=\(code)"))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": [
                "studyId": ["stringValue": studyId],
                "participantId": ["stringValue": participantId],
                "maxUses": ["integerValue": "1"],
                "useCount": ["integerValue": "0"]
            ]
        ])
        let (_, response) = try await URLSession.shared.data(for: request)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, "The Firestore emulator did not take the enrollment code.")
        return code
    }

    /// Moves the enrollment of the participant labelled `participantId` back by `days`, as if they had joined that long ago.
    private static func backdateEnrollment(of participantId: String, byDays days: Int) async throws {
        let listURL = try XCTUnwrap(URL(string: "\(firestoreDocuments)/users?pageSize=300"))
        var listRequest = URLRequest(url: listURL)
        listRequest.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        let (data, _) = try await URLSession.shared.data(for: listRequest)
        let documents = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])["documents"] as? [[String: Any]] ?? []
        let document = try XCTUnwrap(documents.first { document in
            let fields = document["fields"] as? [String: Any]
            let enrollment = (fields?["enrollment"] as? [String: Any])?["mapValue"] as? [String: Any]
            let participant = ((enrollment?["fields"] as? [String: Any])?["participantId"] as? [String: Any])?["stringValue"] as? String
            return participant == participantId
        }, "The participant's enrollment record is missing.")
        let name = try XCTUnwrap(document["name"] as? String)
        let documentPath = try XCTUnwrap(name.components(separatedBy: "/documents/").last)

        let enrolledAt = Date.now.addingTimeInterval(-Double(days) * 86_400)
        let patchURL = try XCTUnwrap(URL(string: "\(firestoreDocuments)/\(documentPath)?updateMask.fieldPaths=enrollment.enrolledAt"))
        var patch = URLRequest(url: patchURL)
        patch.httpMethod = "PATCH"
        patch.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        patch.setValue("application/json", forHTTPHeaderField: "Content-Type")
        patch.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": [
                "enrollment": ["mapValue": ["fields": ["enrolledAt": ["timestampValue": enrolledAt.formatted(.iso8601)]]]]
            ]
        ])
        let (_, response) = try await URLSession.shared.data(for: patch)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200, "The Firestore emulator did not move the enrollment.")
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
        let code = try await Self.createEnrollmentCode(participantId: "ui-test")
        let app = try enrollFromAFreshStart(with: code)

        // The mandatory baseline survey waits as a card until the participant opens it, and keeps chats closed until then:
        // starting one says so, and offers to open the survey.
        let newChat = app.buttons["NewChatButton"]
        let baselineCard = app.buttons["Survey-baseline-0"]
        XCTAssertTrue(baselineCard.waitForExistence(timeout: 20), "The baseline survey's card is missing.")
        XCTAssertFalse(confidentOption(in: app).exists, "The baseline survey opened on its own.")
        XCTAssertTrue(newChat.waitForExistence(timeout: 10))
        newChat.tap()
        let surveyAlert = app.alerts["Answer the Survey First"]
        XCTAssertTrue(surveyAlert.waitForExistence(timeout: 5), "Starting a chat before the required survey did not say why it can't.")
        surveyAlert.buttons["Open Survey"].tap()
        try answerBaselineSurvey(in: app)

        XCTAssertTrue(baselineCard.waitForNonExistence(timeout: 20), "Answering the baseline did not clear its card.")
        newChat.tap()
        XCTAssertFalse(surveyAlert.waitForExistence(timeout: 2), "A chat stays closed after the baseline was answered.")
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

    /// A participant who may be at risk is shown who can help even though the answer fails, and finds it again in the
    /// chat later, because the server flagged it.
    func testCrisisOffersHelpWithoutAnAnswerAndAfterARelaunch() async throws {
        let code = try await Self.createEnrollmentCode(participantId: "ui-test-safety")
        let app = try enrollFromAFreshStart(with: code, scenario: "participantInCrisisWithoutAnswer")
        let baselineCard = app.buttons["Survey-baseline-0"]
        XCTAssertTrue(baselineCard.waitForExistence(timeout: 20), "The baseline survey's card is missing.")
        baselineCard.tap()
        try answerBaselineSurvey(in: app)
        XCTAssertTrue(baselineCard.waitForNonExistence(timeout: 20), "Answering the baseline did not clear its card.")

        app.buttons["NewChatButton"].tap()
        try sendMessage(in: app)

        let support = app.staticTexts["ChatSafetySupportTitle"]
        XCTAssertTrue(support.waitForExistence(timeout: 30), "Nobody who can help was offered.")
        for contact in ["Call 988", "Text 988", "In Danger? Call 911"] {
            XCTAssertTrue(app.descendants(matching: .any)[contact].firstMatch.exists, "'\(contact)' is missing.")
        }
        attachScreen(for: app.windows.firstMatch, named: "Crisis Page")
        app.buttons["Close"].tap()
        XCTAssertTrue(support.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Try Again"].waitForExistence(timeout: 10), "The failed answer does not show.")
        let help = app.buttons["ChatSafetyHelpButton"]
        XCTAssertTrue(help.exists, "Help is out of reach once its page was closed.")
        attachScreen(for: app.windows.firstMatch, named: "Crisis Notice")

        app.terminate()
        app.launchArguments = [
            "--skipOnboarding", "--mode", "study", "--useFirebaseEmulator", "--disableHealthRecords"
        ]
        app.launch()
        let chatRow = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", Self.userMessage)).firstMatch
        XCTAssertTrue(chatRow.waitForExistence(timeout: 20), "The chat did not survive the relaunch.")
        chatRow.tap()
        XCTAssertTrue(help.waitForExistence(timeout: 15), "The flagged chat does not offer help any more.")
        help.tap()
        XCTAssertTrue(support.waitForExistence(timeout: 5))
    }

    /// The study's end: its wrap-up thanks the participant and keeps a required survey ahead of finalizing; once the
    /// wrap-up is over, the app signs the participant out and starts over.
    func testWrapUpThanksAndItsEndStartsOver() async throws {
        let participantId = "ui-test-\(UUID().uuidString)"
        let code = try await Self.createEnrollmentCode(participantId: participantId)
        let app = try enrollFromAFreshStart(with: code)
        XCTAssertTrue(app.buttons["Survey-baseline-0"].waitForExistence(timeout: 20), "The study's home did not appear.")

        // Day 29 of a 28-day study, within its three wrap-up days.
        try await Self.backdateEnrollment(of: participantId, byDays: 29)
        XCTAssertTrue(app.staticTexts["Thank You for Participating"].waitForExistence(timeout: 20), "The wrap-up did not begin.")
        XCTAssertFalse(app.buttons["NewChatButton"].exists, "A chat can still start after the study ended.")
        app.buttons["FinalizeParticipationButton"].tap()
        let surveyAlert = app.alerts["Answer the Survey First"]
        XCTAssertTrue(surveyAlert.waitForExistence(timeout: 5), "Finalizing skipped the required survey that is still due.")
        surveyAlert.buttons["Cancel"].tap()

        // Past the wrap-up, nothing is left to do: the app signs the participant out and starts over.
        try await Self.backdateEnrollment(of: participantId, byDays: 32)
        XCTAssertTrue(app.buttons["Learn More"].waitForExistence(timeout: 30), "The app did not start over once the wrap-up was over.")
    }

    /// A QR code can hold an enrollment code and the study it is for: the code is checked like a typed one, against that
    /// study. A longitudinal study's consent then leads to its own home.
    func testQRCodeEnrollsInTheStudyItNames() async throws {
        let code = try await Self.createEnrollmentCode(participantId: "ui-test-qr", to: Self.otherStudyId)
        let app = launchToJoiningAStudy()

        // A code for another study than the QR code names is refused, without using it up, even when that study could
        // start a session without a code.
        try scanQRCode(of: Self.singleSessionStudyId, holding: code, in: app)
        let refusal = app.alerts.firstMatch
        XCTAssertTrue(refusal.waitForExistence(timeout: 15), "The code of another study was not refused.")
        XCTAssertTrue(refusal.staticTexts.containing(NSPredicate(format: "label CONTAINS 'different study'")).firstMatch.exists)
        refusal.buttons.firstMatch.tap()
        XCTAssertTrue(refusal.waitForNonExistence(timeout: 5))

        try scanQRCode(of: Self.otherStudyId, holding: code, in: app)
        try signConsent(in: app)
        XCTAssertTrue(app.navigationBars["Daily Check-In Demo"].waitForExistence(timeout: 20), "The QR code's study did not open.")
        XCTAssertTrue(app.buttons["Survey-daily-0"].waitForExistence(timeout: 10), "The study's own survey is missing.")
        XCTAssertFalse(app.buttons["Survey-baseline-0"].exists, "Another study's survey shows.")
    }

    /// Chooses the study where the scanner would be, with the enrollment code its QR code holds.
    private func scanQRCode(of studyId: String, holding code: String, in app: XCUIApplication) throws {
        app.buttons["Scan QR Code"].tap()
        XCTAssertTrue(app.navigationBars["Choose a Study"].waitForExistence(timeout: 5))
        let codeField = app.textFields["SimulatedEnrollmentCodeField"]
        XCTAssertTrue(codeField.waitForExistence(timeout: 5))
        try codeField.enter(value: code)
        let study = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", studyId)).firstMatch
        // The list only creates the rows on screen, which on most iPhones leaves out its last ones.
        for _ in 0..<4 where !(study.exists && study.isHittable) {
            app.swipeUp()
        }
        study.tap()
        XCTAssertTrue(app.navigationBars["Choose a Study"].waitForNonExistence(timeout: 5), "Choosing a study did not close the list.")
    }

    /// Launches from a clean slate and enrolls with `code`: the onboarding, the code, and the study's consent.
    private func enrollFromAFreshStart(with code: String, scenario: String? = nil) throws -> XCUIApplication {
        let app = launchToJoiningAStudy(scenario: scenario)
        let codeField = app.textFields["EnrollmentCodeField"]
        XCTAssertTrue(codeField.waitForExistence(timeout: 5))
        try codeField.enter(value: code.lowercased(), options: [.disableKeyboardDismiss])
        app.buttons["Continue"].tap()

        // The code decides the mode: this one belongs to a longitudinal study, so its consent comes next.
        try signConsent(in: app)
        return app
    }

    /// Launches from a clean slate and goes through the onboarding up to its last step.
    ///
    /// - parameter scenario: What the emulator's chat function should stand in for, see the app's `FirebaseMockScenario`.
    private func launchToJoiningAStudy(scenario: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = [
            "--resetPreferences", "--showOnboarding", "--mode", "study", "--useFirebaseEmulator", "--resetFirebaseAccount",
            "--disableHealthRecords"
        ]
        if let scenario {
            app.launchArguments += ["--firebaseMockScenario", scenario]
        }
        app.launch()

        XCTAssertTrue(app.buttons["Learn More"].waitForExistence(timeout: 10))
        app.buttons["Learn More"].tap()
        XCTAssertTrue(app.buttons["I Agree"].waitForExistence(timeout: 5))
        app.buttons["I Agree"].tap()
        completeHealthRecordsStep(in: app)
        XCTAssertTrue(app.staticTexts["Join a Study"].waitForExistence(timeout: 5))
        return app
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
