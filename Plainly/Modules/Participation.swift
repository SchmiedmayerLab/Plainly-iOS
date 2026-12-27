//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Grove
import GroveFoundation
import UIKit


/// What this device's participant takes part in, which decides what is left of it once the app was terminated.
///
/// A longitudinal participant stays signed in for the length of their study and its wrap-up, and is signed out once
/// that is over or they finalize their participation. A single session belongs to whoever holds the device, so it
/// ends with the app: the next launch signs its account out, forgets what the device's screening decided, and starts
/// the next person at the onboarding. iOS gives an app no reliable chance to do this when it is terminated, so it
/// happens at the next launch, before anything reads the account or those decisions.
///
/// What the device takes part in is kept in the keychain next to the account it describes: a reinstall keeps that
/// account but not the app's preferences, and a longitudinal participant must never lose theirs.
@MainActor
final class Participation: Module, EnvironmentAccessible, Sendable {
    private enum Kind: String {
        case longitudinal
        case singleSession
        /// A participation that ended, a single session or a longitudinal study, whose account is still to be signed out.
        case ended
    }

    /// Whether this launch ended the single session the app was terminated in.
    private(set) var endedSingleSession = false

    /// Whether the account of a participation that ended is still to be signed out.
    ///
    /// Signing out waits for the network, so it may take more than the launch that ended the participation.
    var discardsAccount: Bool {
        kind == .ended
    }

    /// Whether the participant is enrolled in a longitudinal study, whose account nothing may replace.
    var isLongitudinal: Bool {
        kind == .longitudinal
    }

    private let kindItem = DeviceKeychainItem(account: "participationKind")

    private var kind: Kind? {
        get {
            kindItem.value.flatMap(Kind.init(rawValue:))
        }
        set {
            guard newValue != kind else {
                return
            }
            if let newValue {
                kindItem.store(newValue.rawValue)
            } else {
                kindItem.clear()
            }
        }
    }

    func configure() {
        if FeatureFlags.resetFirebaseAccount {
            kind = nil
        }
        // Configured while the app finishes launching, which iOS only does for an app the participant opened.
        guard UIApplication.shared.isProtectedDataAvailable else {
            AppDiagnostics.study.notice("The keychain is locked; a single session the app was terminated in ends at the next launch")
            return
        }
        guard kind == .singleSession else {
            return
        }
        // Kept until the account is signed out, so that a launch cut short before then still discards it.
        kind = .ended
        endedSingleSession = true
        if !FeatureFlags.skipOnboarding {
            LocalPreferencesStore.standard[.onboardingFlowComplete] = false
        }
    }

    /// Records that the participant started a single session, which then ends with the app.
    ///
    /// A longitudinal participant keeps their account even when a launch forced a single-session study on them.
    func startedSingleSession() {
        guard kind != .longitudinal else {
            return
        }
        kind = .singleSession
    }

    /// Records that the participant is enrolled in a longitudinal study, which keeps them signed in from now on.
    func enrolledInLongitudinalStudy() {
        kind = .longitudinal
    }

    /// Records that the participant's time in their longitudinal study is over, whose account is to be signed out now.
    func finishedLongitudinalStudy() {
        kind = .ended
    }

    /// Records that the account of the participation that ended is signed out.
    func discardedAccount() {
        // A session started while signing out is the next person's, and ends with the app like any other.
        guard kind == .ended else {
            return
        }
        kind = nil
    }
}
