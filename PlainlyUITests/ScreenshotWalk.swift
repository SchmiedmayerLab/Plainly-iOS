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


/// The screens the App Store and the README show, walked the same way for both.
///
/// `fastlane screenshots` runs the App Store walk and collects what ``snapshot(_:)`` writes; `scripts/readme-screenshots.sh`
/// runs the README walk and shoots the simulator through RocketSim on every `CAPTURE` line the same call prints.
@MainActor
enum ScreenshotWalk {
    /// A state of the demo voice conversation worth a picture.
    enum VoiceMoment {
        case listening
        case thinking
        case speaking

        var label: String {
            switch self {
            case .listening: "Listening"
            case .thinking: "Thinking…"
            case .speaking: "Speaking"
            }
        }
    }

    private static var app: XCUIApplication?
    private static var directory: URL?

    /// Whether `scripts/readme-screenshots.sh` is driving the walk, which pauses after every picture until the
    /// marker has reached the script.
    static var isReadmeRun: Bool {
        ProcessInfo.processInfo.environment["PLAINLY_README_SCREENSHOTS"] == "1"
    }

    /// The welcome and the disclaimer behind it; the README starts at the disclaimer.
    static func welcomeAndDisclaimer(capturesWelcome: Bool = true) {
        let app = launch(arguments: ["-onboardingFlow.complete", "NO", "--showOnboarding", "--sampleHealthRecords"])
        XCTAssertTrue(app.staticTexts["Plainly"].waitForExistence(timeout: 10))
        if capturesWelcome {
            snapshot("00_Welcome")
        }

        app.buttons["Learn More"].tap()
        XCTAssertTrue(app.staticTexts["Disclaimer"].waitForExistence(timeout: 5))
        let agreementButton = app.buttons["I Agree"]
        let visibleElements = ["Informational Use", "Model Limitations", "Clinical Questions", "Research Use Only"]
            .map { app.staticTexts[$0] } + [agreementButton]
        let visibleFrame = app.windows.firstMatch.frame
        for element in visibleElements {
            XCTAssertTrue(element.waitForExistence(timeout: 5))
            XCTAssertTrue(visibleFrame.contains(element.frame))
        }
        XCTAssertTrue(agreementButton.isHittable)
        snapshot("01_Disclaimer")
        app.terminate()
    }

    static func studyHome() {
        let app = launch(arguments: ["-onboardingFlow.complete", "YES", "--skipOnboarding", "--mode", "study:edu.stanford.plainly.usabilityStudy"])
        XCTAssertTrue(app.staticTexts["Plainly User Study"].waitForExistence(timeout: 10))
        snapshot("02_Study")
        app.terminate()
    }

    static func questionnaire() {
        let app = launch(arguments: [
            "-onboardingFlow.complete", "YES", "--skipOnboarding", "--resetPreferences", "--mode", "study:edu.stanford.plainly.spineAI"
        ])
        let startQuestionnaire = app.buttons["Start Questionnaire"]
        XCTAssertTrue(startQuestionnaire.waitForExistence(timeout: 10))
        startQuestionnaire.tap()
        XCTAssertTrue(app.staticTexts["Triage Questions"].waitForExistence(timeout: 30))
        snapshot("03_Questionnaire")
        app.terminate()
    }

    /// The first task's instructions over the chat, then the chat with the emulator's opening summary and a question
    /// typed but not yet sent, since the emulator answers every turn with the same text.
    static func instructionsAndChat() throws {
        let app = launch(arguments: [
            "-onboardingFlow.complete", "YES", "--skipOnboarding", "--resetRetainedReports", "--useFirebaseEmulator",
            "--mode", "study:edu.stanford.plainly.usabilityStudy"
        ])
        let startSession = app.buttons["Start Session"]
        XCTAssertTrue(startSession.waitForExistence(timeout: 10))
        startSession.tap()
        XCTAssertTrue(app.staticTexts["Welcome"].waitForExistence(timeout: 30))
        // The summary loads behind the instructions, and the picture shows it there.
        let summary = ProcessInfo.processInfo.environment["PLAINLY_MOCK_CHAT_RESPONSE"] ?? ""
        XCTAssertFalse(summary.isEmpty, "PLAINLY_MOCK_CHAT_RESPONSE names the summary the emulator answers with.")
        let response = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", summary)).firstMatch
        XCTAssertTrue(response.waitForExistence(timeout: 30))
        snapshot("04_Instructions")

        // The chat's own close button sits above the sheet's; the sheet's is the lower one.
        let closeButtons = app.buttons.matching(identifier: "Close").allElementsBoundByIndex
        let sheetClose = try XCTUnwrap(closeButtons.max { $0.frame.minY < $1.frame.minY })
        sheetClose.tap()
        let messageField = app.textFields["Message Input Textfield"]
        XCTAssertTrue(messageField.waitForExistence(timeout: 5))
        try messageField.enter(value: "What does my most recent diagnosis mean for me?", options: [.disableKeyboardDismiss])
        snapshot("05_Chat")
        app.terminate()
    }

    /// The voice conversation played by the demo presenter, taken at each of `shots` as the demo reaches it.
    static func voiceConversation(
        shots: [(name: String, moment: VoiceMoment)] = [
            ("06_Voice_Listening", .listening),
            ("07_Voice_Thinking", .thinking),
            ("08_Voice_Speaking", .speaking)
        ]
    ) throws {
        let app = launch(arguments: [
            "-onboardingFlow.complete", "YES", "--skipOnboarding", "--resetRetainedReports", "--useFirebaseEmulator",
            "--mode", "study:edu.stanford.plainly.usabilityStudy", "--interactionMode", "voice", "--voiceDemo"
        ])
        let startSession = app.buttons["Start Session"]
        XCTAssertTrue(startSession.waitForExistence(timeout: 10))
        startSession.tap()
        XCTAssertTrue(app.staticTexts["Welcome"].waitForExistence(timeout: 30))
        let closeButtons = app.buttons.matching(identifier: "Close").allElementsBoundByIndex
        let sheetClose = try XCTUnwrap(closeButtons.max { $0.frame.minY < $1.frame.minY })
        sheetClose.tap()
        // The captions read as "You said: …" and "Assistant: …" to VoiceOver, so they are found by content.
        let question = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "MRI report")).firstMatch
        let answer = app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "disc bulge")).firstMatch
        for (name, moment) in shots {
            // The answer is only spoken for a few seconds; catching it as it starts leaves time for the picture.
            if moment == .speaking {
                XCTAssertTrue(app.staticTexts[VoiceMoment.thinking.label].waitForExistence(timeout: 20))
            }
            XCTAssertTrue(app.staticTexts[moment.label].waitForExistence(timeout: 20), "The demo never reached \(moment.label).")
            XCTAssertTrue((moment == .speaking ? answer : question).waitForExistence(timeout: 5))
            // The captions slide in; the shot should show them settled.
            usleep(400_000)
            snapshot(name)
        }
        app.terminate()
    }

    private static func launch(arguments: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        setupSnapshot(app)
        app.launchArguments += arguments + ["--disableHealthRecords"]
        if arguments.contains("--useFirebaseEmulator") {
            app.launchArguments.append("--resetFirebaseAccount")
        } else {
            app.launchArguments.append("--disableFirebase")
        }
        app.launch()
        XCUIDevice.shared.orientation = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]?.hasPrefix("iPad") == true
            ? .landscapeLeft
            : .portrait
        return app
    }

    private static func setupSnapshot(_ app: XCUIApplication) {
        Self.app = app
        guard let simulatorHostHome = ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"] else {
            XCTFail("Unable to locate the simulator host home directory.")
            return
        }
        let cacheDirectory = URL(fileURLWithPath: simulatorHostHome)
            .appendingPathComponent("Library/Caches/tools.fastlane", isDirectory: true)
        directory = cacheDirectory.appendingPathComponent("screenshots", isDirectory: true)
        if let language = try? String(contentsOf: cacheDirectory.appendingPathComponent("language.txt"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !language.isEmpty {
            app.launchArguments += ["-AppleLanguages", "(\(language))"]
        }
        if let locale = try? String(contentsOf: cacheDirectory.appendingPathComponent("locale.txt"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), !locale.isEmpty {
            app.launchArguments += ["-AppleLocale", locale]
        }
        app.launchArguments += ["-FASTLANE_SNAPSHOT", "YES", "-ui_testing"]
    }

    private static func snapshot(_ name: String) {
        guard app != nil, let directory, var simulatorName = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] else {
            XCTFail("Screenshot support was not configured.")
            return
        }
        simulatorName = simulatorName.replacingOccurrences(of: "Clone [0-9]+ of ", with: "", options: .regularExpression)
        let outputURL = directory.appendingPathComponent("\(simulatorName)-\(name).png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let screenshot = XCUIScreen.main.screenshot()
            let image = XCUIDevice.shared.orientation.isLandscape ? fixedLandscapeOrientation(of: screenshot.image) : screenshot.image
            guard let data = image.pngData() else {
                XCTFail("Unable to encode screenshot \(name) as PNG.")
                return
            }
            try data.write(to: outputURL, options: .atomic)
        } catch {
            XCTFail("Unable to write screenshot \(name): \(error.localizedDescription)")
        }
        // The README script shoots on this line; the pause keeps the screen still until the line has reached it.
        print("CAPTURE \(name.drop { $0.isNumber || $0 == "_" })")
        if isReadmeRun {
            sleep(6)
        }
    }

    private static func fixedLandscapeOrientation(of image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }
}
