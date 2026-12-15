//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import FirebaseFirestore
import Grove
import GroveFirebaseConfiguration


/// Points Firestore at the emulator when the app runs against one, before anything reads from it.
///
/// Firestore keeps a cache on the device, so the participant's chats show right away and what they write while
/// offline reaches the server once they are back. Emulator runs keep it in memory, since the emulator forgets
/// everything when it stops.
final class FirestoreConfiguration: Module {
    // periphery:ignore - declared so Firebase is configured before Firestore's settings are applied
    @Dependency(ConfigureFirebaseApp.self) private var configureFirebaseApp

    private let emulatorHost: String?

    init(emulatorHost: String? = nil) {
        self.emulatorHost = emulatorHost
    }

    func configure() {
        let settings = FirestoreSettings()
        if let emulatorHost {
            settings.host = "\(emulatorHost):8080"
            settings.isSSLEnabled = false
            settings.cacheSettings = MemoryCacheSettings()
        }
        Firestore.firestore().settings = settings
    }
}
