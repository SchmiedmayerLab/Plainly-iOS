//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

@preconcurrency import FirebaseAuth
import Foundation
import Grove
import GroveFirebaseAccount
import Observation
import UIKit


/// The participant's anonymous Firebase account, which everything they contribute is attributed to.
///
/// There is no login: the first launch creates an anonymous account, and every later launch has to use that same
/// one. A second account would split one participant's chats, answers and consent across two identities, so this
/// module never creates one on its own once a longitudinal participant has one. It remembers that account's id in the
/// keychain, which, like Firebase's own session, outlives a reinstall; if Firebase ever comes up without that account
/// signed in, the participant is told to contact the study team instead of being given a fresh identity.
///
/// A single session's account is different: the session ends with the app (see ``Participation``), and the next
/// launch signs its account out, so the next person who picks up the device starts with an account of their own. The
/// same happens to a longitudinal participant's account once their study and its wrap-up are over. An account that
/// took part in no longitudinal study is replaced, too, if Firebase loses it; nobody's data is split.
///
/// The keychain is unreadable until the device is first unlocked after a restart, and iOS can launch an app
/// before that. Firebase would then report no account, so nothing happens here until protected data is available.
@MainActor
@Observable
final class ParticipantAccount: Module, EnvironmentAccessible, Sendable {
    enum State: Equatable {
        /// Waiting for the keychain or for Firebase.
        case signingIn
        /// The account everything is attributed to is signed in.
        case signedIn(userId: String)
        /// Creating the first account failed, most likely without a network connection; the next request retries.
        case failed
        /// The longitudinal participant's account is no longer signed in, and no other one may take its place.
        case unavailable(previousUserId: String)
    }

    enum AccountError: LocalizedError {
        case notSignedIn
        case unavailable

        var errorDescription: String? {
            switch self {
            case .notSignedIn:
                String(localized: "Plainly could not connect to the study server. Check your internet connection and try again.")
            case .unavailable:
                String(localized: "Your study account is unavailable on this device. Please contact the study team.")
            }
        }
    }

    @ObservationIgnored @Dependency(FirebaseAccountService.self) private var accountService
    @ObservationIgnored @Dependency(Participation.self) private var participation

    private(set) var state: State = .signingIn

    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var replacementTask: Task<Void, Never>?
    @ObservationIgnored private var authStateListener: AuthStateDidChangeListenerHandle?
    /// The account this device created, which outlives a reinstall.
    @ObservationIgnored private let anchor = DeviceKeychainItem(account: "anonymousUserId")

    func configure() {
        // Clearing the session synchronously guarantees that no user exists once retained reports are retried,
        // which is the gap the delayed sign-in then holds open.
        if FeatureFlags.useSlowFirebaseAuth {
            try? Auth.auth().signOut()
        }
        signInTask = Task {
            await establishAccount()
            observeAuthState()
        }
    }

    /// The id of the signed-in participant, once the launch has signed them in.
    ///
    /// Retries a first sign-in that failed; never replaces an account that went missing.
    func userId() async throws -> String {
        await signInTask?.value
        await replacementTask?.value
        if state == .failed {
            await signInIfNeverSignedIn()
        }
        switch state {
        case .signedIn(let userId):
            return userId
        case .unavailable:
            throw AccountError.unavailable
        case .signingIn, .failed:
            throw AccountError.notSignedIn
        }
    }

    /// Signs out the account of a participation that ended and signs in a new one, so the device starts over.
    ///
    /// The study keeps everything the participant contributed under the old account. If signing out fails, the next
    /// launch tries again.
    func replaceEndedAccount() async {
        await signInTask?.value
        let task = Task {
            guard participation.discardsAccount else {
                return
            }
            try? await accountService.logout()
            anchor.clear()
            guard Auth.auth().currentUser == nil else {
                return
            }
            participation.discardedAccount()
            await signInIfNeverSignedIn()
        }
        replacementTask = task
        await task.value
    }

    private func establishAccount() async {
        await waitForProtectedData()
        if FeatureFlags.resetFirebaseAccount || participation.discardsAccount {
            try? await accountService.logout()
            anchor.clear()
            if Auth.auth().currentUser == nil {
                participation.discardedAccount()
            }
        }
        if FeatureFlags.useSlowFirebaseAuth {
            try? await Task.sleep(for: .seconds(5))
        }
        if let user = Auth.auth().currentUser {
            adopt(user)
        } else if let previousUserId = anchor.value, participation.isLongitudinal {
            AppDiagnostics.firebase.fault("The participant's anonymous account is no longer signed in; not creating another one")
            state = .unavailable(previousUserId: previousUserId)
        } else {
            anchor.clear()
            await signInIfNeverSignedIn()
        }
    }

    /// Creates the participant's account, which only ever happens on a device that never had one.
    private func signInIfNeverSignedIn() async {
        guard anchor.value == nil else {
            return
        }
        do {
            try await accountService.signUpAnonymously()
        } catch {
            AppDiagnostics.firebase.logError(error, context: "Firebase anonymous authentication")
        }
        guard let user = Auth.auth().currentUser else {
            state = .failed
            return
        }
        adopt(user)
    }

    private func adopt(_ user: User) {
        if let anchoredUserId = anchor.value, anchoredUserId != user.uid {
            // Nothing in the app signs another account in; keep using the one Firebase has, and leave a trace.
            AppDiagnostics.firebase.fault("The signed-in account differs from the one this device created")
        }
        if anchor.value != user.uid {
            anchor.store(user.uid)
        }
        state = .signedIn(userId: user.uid)
    }

    /// Follows Firebase signing the account out, e.g. after the server disabled it, and back in.
    private func observeAuthState() {
        authStateListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                if let user {
                    self.adopt(user)
                } else if let previousUserId = self.anchor.value, self.participation.isLongitudinal {
                    AppDiagnostics.firebase.fault("The participant's anonymous account was signed out")
                    self.state = .unavailable(previousUserId: previousUserId)
                } else if self.anchor.value != nil {
                    // Nobody's study depends on this account; the next request signs in a new one.
                    self.anchor.clear()
                    self.state = .failed
                }
            }
        }
    }

    private func waitForProtectedData() async {
        guard !UIApplication.shared.isProtectedDataAvailable else {
            return
        }
        AppDiagnostics.firebase.notice("Waiting for the device to be unlocked before signing in")
        let notifications = NotificationCenter.default.notifications(named: UIApplication.protectedDataDidBecomeAvailableNotification)
        for await _ in notifications {
            break
        }
    }
}
