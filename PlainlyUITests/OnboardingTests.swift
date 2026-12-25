//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2023 Stanford University
//
// SPDX-License-Identifier: MIT
//

import XCTest
import XCTestExtensions
import XCTHealthKit


@MainActor
class OnboardingTests: XCTestCase, Sendable {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    func testOnboardingActionsReachStudyHomeWithSyntheticRecords() {
        let app = XCUIApplication()
        app.launchArguments = [
            "--showOnboarding",
            "--mode",
            "study:edu.stanford.plainly.usabilityStudy",
            "--sampleHealthRecords",
            "--disableFirebase",
            "--disableHealthRecords"
        ]
        app.launch()
        for (title, action) in [("Plainly", "Learn More"), ("Disclaimer", "I Agree")] {
            XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 10))
            let button = app.buttons[action]
            XCTAssertTrue(button.isHittable)
            attachScreen(for: app.windows.firstMatch, named: title)
            button.tap()
        }
        if app.staticTexts["Health Records Access"].waitForExistence(timeout: 5) {
            let proceed = app.buttons["Continue"]
            XCTAssertTrue(proceed.isHittable)
            proceed.tap()
        }
        XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label BEGINSWITH 'Health records since:'"))
            .firstMatch.waitForExistence(timeout: 15))
    }
    
    
    /// Onboarding goes straight from the disclaimer to health records: inference is configured by the
    /// study and served by the Firebase function, so there is nothing for the participant to set up.
    func testOnboardingFlow() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments = ["--resetPreferences", "--showOnboarding", "--mode", "study"]
        app.launch()
        try app.navigateOnboardingFlowWelcome()
        try app.navigateOnboardingFlowDisclaimers()

        XCTAssertFalse(app.textFields["API Token…"].exists)
        XCTAssertFalse(app.buttons["Save Model Selection"].exists)

        try app.navigateOnboardingFlowHealthKitAccess()
        expectFailureWhereSampleHealthRecordAccountsAreMissing {
            handleHealthRecordsAuthorization(systemUnderTest: app, accounts: [.sampleA], requireSheetToAppear: true)
            XCTAssertTrue(app.staticTexts["Health Records Access"].waitForNonExistence(timeout: 10))
        }
    }

    func testOnboardingContinuesWhenHealthRecordsAuthorizationIsCancelled() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments = ["--resetPreferences", "--showOnboarding", "--mode", "study"]
        app.launch()
        try app.navigateOnboardingFlowWelcome()
        try app.navigateOnboardingFlowDisclaimers()
        try app.navigateOnboardingFlowHealthKitAccess()

        XCTAssertTrue(
            app.navigationBars["HealthUI.ClinicalAuthorizationAccountsIntroView"].waitForExistence(timeout: 10)
        )
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Health Records Access"].waitForNonExistence(timeout: 10))
        // The onboarding ends where the participant joins a study: with a code, or with a session's QR code.
        XCTAssertTrue(app.staticTexts["Join a Study"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Scan QR Code"].exists)

        app.terminate()
        // The first launch already started clean; a second reset would forget what the participant just decided.
        app.launchArguments = ["--showOnboarding", "--mode", "study"]
        app.launch()
        try app.navigateOnboardingFlowWelcome()
        try app.navigateOnboardingFlowDisclaimers()
        try app.navigateOnboardingFlowHealthKitAccess()
        XCTAssertTrue(
            app.navigationBars["HealthUI.ClinicalAuthorizationAccountsIntroView"].waitForExistence(timeout: 10)
        )
        app.navigationBars.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Health Records Access"].waitForNonExistence(timeout: 10))
    }

    func testOnboardingContinuesWhenNoHealthRecordsAreShared() throws {
        let app = XCUIApplication()
        app.resetAuthorizationStatus(for: .health)
        app.launchArguments = ["--resetPreferences", "--showOnboarding", "--mode", "study"]
        app.launch()
        try app.navigateOnboardingFlowWelcome()
        try app.navigateOnboardingFlowDisclaimers()
        try app.navigateOnboardingFlowHealthKitAccess()
        // Everything after declining depends on the decision being made, so it stays in the expected failure.
        try expectFailureWhereSampleHealthRecordAccountsAreMissing {
            declineHealthRecordsAuthorization(systemUnderTest: app)
            XCTAssertTrue(app.staticTexts["Health Records Access"].waitForNonExistence(timeout: 10))

            app.terminate()
            // The first launch already started clean; a second reset would forget what the participant just decided.
            app.launchArguments = ["--showOnboarding", "--mode", "study"]
            app.launch()
            try app.navigateOnboardingFlowWelcome()
            try app.navigateOnboardingFlowDisclaimers()
            try app.navigateOnboardingFlowHealthKitAccess()
            XCTAssertTrue(app.staticTexts["Health Records Access"].waitForNonExistence(timeout: 10))
            XCTAssertFalse(
                app.navigationBars["HealthUI.ClinicalAuthorizationAccountsIntroView"].waitForExistence(timeout: 2)
            )
        }
    }

    /// The iOS 27.2 simulator runtime no longer ships the Health Records sample accounts (iOS 27.0 still does; 27.1 is
    /// untested), so the Health app can't offer "Sample Institution A" and the authorization sheet stops at
    /// "No Accounts Added". Only failures inside `section` are expected: the onboarding steps before the Health Records
    /// sheet still fail the test as usual. Non-strict, so runtimes that still have the sample accounts keep passing.
    /// Remove once simulators ship the sample accounts again: https://github.com/SchmiedmayerLab/Plainly-iOS/issues/48
    private func expectFailureWhereSampleHealthRecordAccountsAreMissing(_ section: () throws -> Void) rethrows {
        var sampleAccountsAreMissing = false
        if #available(iOS 27.1, *) {
            sampleAccountsAreMissing = true
        }
        try XCTExpectFailure(
            "The iOS 27.2 simulator runtime no longer includes the Health Records sample accounts (Plainly-iOS#48)",
            enabled: sampleAccountsAreMissing,
            strict: false,
            failingBlock: section
        )
    }

    private func declineHealthRecordsAuthorization(systemUnderTest app: XCUIApplication) {
        XCTAssertTrue(
            app.navigationBars["HealthUI.ClinicalAuthorizationAccountsIntroView"].waitForExistence(timeout: 10)
        )
        app.buttons["Next"].tap()
        addSampleHealthRecordAccountIfNeeded(systemUnderTest: app)

        for _ in 0..<2 {
            XCTAssertTrue(app.buttons["Next"].waitForExistence(timeout: 5))
            app.buttons["Next"].tap()
        }

        XCTAssertTrue(app.buttons["Don’t Share"].waitForExistence(timeout: 5))
        app.buttons["Don’t Share"].tap()
    }

    private func addSampleHealthRecordAccountIfNeeded(systemUnderTest app: XCUIApplication) {
        guard !app.staticTexts["Sample Location A"].waitForExistence(timeout: 2) else {
            return
        }
        app.staticTexts["Add Account"].tap()

        let healthApp = XCUIApplication.healthApp
        handleHealthAppOnboardingIfNecessary(healthApp)
        let getStartedButton = healthApp.buttons["UIA.Health.SuggestedAction.SetUpClinicalRecords.PrimaryButton"]
        let addInstitutionButton = healthApp.staticTexts["Sample Institution A"]
        if getStartedButton.waitForExistence(timeout: 5),
           !(healthApp.staticTexts["Suggestions"].waitForExistence(timeout: 2)
             && addInstitutionButton.waitForExistence(timeout: 2)) {
            for _ in 0..<2 where !getStartedButton.isHittable {
                healthApp.swipeUp()
            }
            XCTAssertTrue(getStartedButton.isHittable)
            getStartedButton.tap()
        }

        let allowButton = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow Once"]
        if allowButton.waitForExistence(timeout: 5) {
            allowButton.tap()
        }
        XCTAssertTrue(addInstitutionButton.waitForExistence(timeout: 5))
        addInstitutionButton.tap()
        XCTAssertTrue(healthApp.staticTexts["Connect Account"].waitForExistence(timeout: 5))
        healthApp.staticTexts["Connect Account"].tap()
        XCTAssertTrue(healthApp.staticTexts["Done"].waitForExistence(timeout: 5))
        healthApp.staticTexts["Done"].tap()
    }
}


extension XCUIApplication {
    fileprivate func navigateOnboardingFlowWelcome() throws {
        XCTAssertTrue(staticTexts["Plainly"].waitForExistence(timeout: 5))
        XCTAssertTrue(buttons["Learn More"].waitForExistence(timeout: 2))
        buttons["Learn More"].tap()
    }
    
    
    fileprivate func navigateOnboardingFlowDisclaimers() throws {
        XCTAssertTrue(staticTexts["Disclaimer"].waitForExistence(timeout: 2))
        for title in ["Informational Use", "Model Limitations", "Clinical Questions", "Research Use Only"] {
            XCTAssertTrue(staticTexts[title].waitForExistence(timeout: 2))
        }
        XCTAssertTrue(buttons["I Agree"].waitForExistence(timeout: 2))
        buttons["I Agree"].tap()
    }
    
    
    fileprivate func navigateOnboardingFlowHealthKitAccess() throws {
        XCTAssertTrue(staticTexts["Health Records Access"].waitForExistence(timeout: 2))
        XCTAssertTrue(buttons["Continue"].waitForExistence(timeout: 2))
        buttons["Continue"].tap()
    }
}
