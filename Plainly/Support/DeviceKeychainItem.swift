//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import Security


/// A short text this device keeps in its keychain, where it outlives a reinstall, unlike the app's preferences.
///
/// Only ever readable after the first unlock, and never migrated to another device, like the participant's account.
struct DeviceKeychainItem {
    private static let service = "edu.stanford.plainly.participantAccount"

    let account: String

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account
        ]
    }

    var value: String? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func store(_ value: String) {
        clear()
        var item = query
        item[kSecValueData as String] = Data(value.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(item as CFDictionary, nil)
        if status != errSecSuccess {
            AppDiagnostics.firebase.error("Storing \(account, privacy: .public) in the keychain failed; status=\(status)")
        }
    }

    func clear() {
        SecItemDelete(query as CFDictionary)
    }
}
