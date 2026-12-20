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
/// The App Store lane gives each display its own capture directory. The README script captures the
/// simulator through RocketSim when the walk prints a `CAPTURE` marker.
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

    private static var storeDirectory: URL? {
        ProcessInfo.processInfo.environment["PLAINLY_STORE_SCREENSHOTS"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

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

        dismissInstructions(in: app)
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
        dismissInstructions(in: app)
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

    private static func dismissInstructions(in app: XCUIApplication) {
        let close = app.buttons["CloseTaskInstructions"]
        XCTAssertTrue(close.waitForExistence(timeout: 5))
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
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
        let environment = ProcessInfo.processInfo.environment
        let landscape = environment["PLAINLY_STORE_ORIENTATION"].map { $0 == "landscape" }
            ?? (environment["SIMULATOR_DEVICE_NAME"]?.hasPrefix("iPad") == true)
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        return app
    }

    private static func setupSnapshot(_ app: XCUIApplication) {
        Self.app = app
        if let storeDirectory {
            directory = storeDirectory
            app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-FASTLANE_SNAPSHOT", "YES", "-ui_testing"]
            return
        }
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
        guard let app, let directory, var simulatorName = ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] else {
            XCTFail("Screenshot support was not configured.")
            return
        }
        simulatorName = simulatorName.replacingOccurrences(of: "Clone [0-9]+ of ", with: "", options: .regularExpression)
        if let storeDirectory {
            let ready = storeDirectory.appendingPathComponent("\(name).ready")
            let capture = storeDirectory.appendingPathComponent("\(name).png")
            do {
                try Data().write(to: ready, options: .atomic)
                let finished = NSPredicate { _, _ in FileManager.default.fileExists(atPath: capture.path) }
                let expectation = XCTNSPredicateExpectation(predicate: finished, object: nil)
                XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 60), .completed, "Waiting for \(name)")
            } catch {
                XCTFail("Unable to request screenshot \(name): \(error.localizedDescription)")
            }
            return
        }
        let outputURL = directory.appendingPathComponent("\(simulatorName)-\(name).png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let screenshot = app.windows.firstMatch.activeDisplayScreenshot()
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
