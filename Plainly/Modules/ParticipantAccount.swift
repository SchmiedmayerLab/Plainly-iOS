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
import Security
import UIKit


/// Remembers which anonymous account this device created, in a keychain item that survives a reinstall.
///
/// Only ever readable after the first unlock, and never migrated to another device, like the account itself.
private struct AccountAnchor {
    private static let service = "edu.stanford.plainly.participantAccount"
    private static let account = "anonymousUserId"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account
        ]
    }

    var userId: String? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func store(_ userId: String) {
        clear()
        var item = query
        item[kSecValueData as String] = Data(userId.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess {
            AppDiagnostics.firebase.error("Storing the participant account id failed; status=\(status)")
        }
    }

    func clear() {
        SecItemDelete(query as CFDictionary)
    }
}


/// The participant's anonymous Firebase account, which everything they contribute is attributed to.
///
/// There is no login: the first launch creates an anonymous account, and every later launch has to use that same
/// one. A second account would split one participant's chats, answers and consent across two identities, so this
/// module never creates one once it created the first. It remembers that account's id in the keychain, which,
/// like Firebase's own session, outlives a reinstall; if Firebase ever comes up without that account signed in,
/// the participant is told to contact the study team instead of being given a fresh identity.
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
        /// The account this device created is no longer signed in, and no other one may take its place.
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

    private(set) var state: State = .signingIn

    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var authStateListener: AuthStateDidChangeListenerHandle?
    @ObservationIgnored private let anchor = AccountAnchor()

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

    private func establishAccount() async {
        await waitForProtectedData()
        // Emulator runs start from a fresh account, since the emulator forgets the one the simulator keeps.
        if FeatureFlags.useFirebaseEmulator && !FeatureFlags.keepFirebaseAccount {
            try? await accountService.logout()
            anchor.clear()
        }
        if FeatureFlags.useSlowFirebaseAuth {
            try? await Task.sleep(for: .seconds(5))
        }
        if let user = Auth.auth().currentUser {
            adopt(user)
        } else if let previousUserId = anchor.userId {
            AppDiagnostics.firebase.fault("The participant's anonymous account is no longer signed in; not creating another one")
            state = .unavailable(previousUserId: previousUserId)
        } else {
            await signInIfNeverSignedIn()
        }
    }

    /// Creates the participant's account, which only ever happens on a device that never had one.
    private func signInIfNeverSignedIn() async {
        guard anchor.userId == nil else {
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
        if let anchoredUserId = anchor.userId, anchoredUserId != user.uid {
            // Nothing in the app signs another account in; keep using the one Firebase has, and leave a trace.
            AppDiagnostics.firebase.fault("The signed-in account differs from the one this device created")
        }
        if anchor.userId != user.uid {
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
                } else if let previousUserId = self.anchor.userId {
                    AppDiagnostics.firebase.fault("The participant's anonymous account was signed out")
                    self.state = .unavailable(previousUserId: previousUserId)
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
