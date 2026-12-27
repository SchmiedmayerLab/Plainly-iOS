//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2023 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Grove
import GroveFoundation
import PlainlyShared
import SwiftUI


@main
struct Plainly: App {
    /// How this launch runs: the `--mode` launch argument wins over the configuration file.
    nonisolated static let mode: AppLaunchMode = {
        let argv = CommandLine.arguments
        return argv.firstIndex(of: "--mode")
            .flatMap { argv[safe: $0 + 1] }
            .flatMap { AppLaunchMode(rawValue: $0) }
        ?? AppConfigFile.current().appLaunchMode
    }()

    /// The study every launch is for, when the launch mode names one the app knows.
    nonisolated static let launchStudy: Study? = {
        guard case .study(let id) = mode else {
            return nil
        }
        guard let study = Study.enrollable(withId: id) else {
            AppDiagnostics.configuration.fault("The launch mode names an unknown study: \(id, privacy: .public)")
            return nil
        }
        return study
    }()

    /// The single-session study every launch opens, which skips joining a study in the onboarding.
    nonisolated static var launchSingleSessionStudy: Study? {
        launchStudy.flatMap { $0.isLongitudinal ? nil : $0 }
    }

    /// The longitudinal study every launch is for, which is the only one the onboarding then takes a code to.
    nonisolated static var launchLongitudinalStudy: Study? {
        launchStudy.flatMap { $0.isLongitudinal ? $0 : nil }
    }

    @UIApplicationDelegateAdaptor(PlainlyDelegate.self) var appDelegate

    var body: some Scene {
        WindowGroup {
            if ProcessInfo.processInfo.isiOSAppOnMac {
                CreateEnrollmentQRCodeSheet()
            } else {
                RootView()
                    .grove(appDelegate)
            }
        }
    }

    init() {
        // Lets a UI test start from a clean slate without deleting the app, which the simulator does not always survive.
        if FeatureFlags.resetPreferences, let bundleIdentifier = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleIdentifier)
        }
        let preferences = LocalPreferencesStore.standard
        if FeatureFlags.showOnboarding {
            preferences[.onboardingFlowComplete] = false
        } else if FeatureFlags.skipOnboarding {
            preferences[.onboardingFlowComplete] = true
        }
    }
}
