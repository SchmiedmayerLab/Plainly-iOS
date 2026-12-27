//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2023 Stanford University
//
// SPDX-License-Identifier: MIT
//

import FirebaseCore
import GeneratedOpenAIClient // periphery:ignore - false positive
@_spi(APISupport) import Grove
import GroveAccount
import GroveFirebaseAccount
import GroveFirebaseConfiguration
import GroveFirebaseStorage
import GroveFoundation
import GroveHealthKit
import GroveKeychainStorage
import GroveLLM
import GroveLLMOpenAI
import GroveLLMOpenAIRealtime
import PlainlyShared


final class PlainlyDelegate: GroveAppDelegate {
    /// The Firebase emulators bind to IPv4, while `localhost` resolves to `::1` first in the simulator,
    /// so the emulator hosts have to be addressed by their IPv4 address.
    private static let emulatorHost = "127.0.0.1"

    override var configuration: Configuration {
        Configuration(standard: PlainlyStandard()) {
            // Ends the single session the app was terminated in, before anything reads the account or screening.
            Participation()
            Connectivity()
            if !FeatureFlags.disableFirebase, let config = firebaseConfig {
                firebaseModules(using: config)
            }
            ChatSafety()
            let chatInterceptor = FirebaseChatInterceptor()
            chatInterceptor
            FHIRInterpretationModule()
            Screening()
            HealthKit {
                if !FeatureFlags.disableHealthRecords, HKHealthStore().supportsHealthRecords() {
                    RequestReadAccess(other: PlainlyStandard.recordTypes)
                    for type in PlainlyStandard.recordTypes {
                        CollectSamples(type, start: .manual, continueInBackground: false, timeRange: .newSamples)
                    }
                }
            }
            LLMRunner {
                // `chatInterceptor` reroutes every request to the Firebase chat function, which holds
                // the inference credentials, so the platform itself never authenticates.
                LLMOpenAIPlatform(configuration: .init(
                    authToken: .none,
                    apiMode: .fixed(.responses),
                    streamingFallback: false,
                    concurrentStreams: 100,
                    retryPolicy: .attempts(3),
                    middlewares: [chatInterceptor]
                ))
                // Voice sessions carry their own short-lived secret and endpoint, minted per session by the
                // `realtimeSession` function, so this platform authenticates nothing either.
                LLMOpenAIRealtimePlatform(configuration: .init(authToken: .none))
            }
        }
    }

    private var firebaseConfig: AppConfigFile.FirebaseConfigDictionary? {
        let config = FeatureFlags.useFirebaseEmulator ? .emulator : AppConfigFile.current().firebaseConfig
        guard let config else {
            AppDiagnostics.configuration.fault("Firebase configuration is unavailable")
            return nil
        }
        let missingKeys = config.missingRequiredKeys
        guard missingKeys.isEmpty else {
            AppDiagnostics.configuration.fault(
                "Firebase configuration contains missing or invalid required keys: \(missingKeys.joined(separator: ","), privacy: .public)"
            )
            return nil
        }
        return config
    }
    
    private var accountEmulatorSettings: (host: String, port: Int)? {
        if FeatureFlags.useFirebaseEmulator {
            (host: Self.emulatorHost, port: 9099)
        } else {
            nil
        }
    }


    @ModuleBuilder
    private func firebaseModules(using config: AppConfigFile.FirebaseConfigDictionary) -> ModuleCollection {
        let options = firebaseOptions(using: config)
        ConfigureFirebaseApp(options: options)
        AccountConfiguration(
            service: FirebaseAccountService(
                providers: [],
                emulatorSettings: accountEmulatorSettings
            ),
            configuration: []
        )
        if FeatureFlags.useFirebaseEmulator {
            FirebaseStorageConfiguration(emulatorSettings: (host: Self.emulatorHost, port: 9199))
            FirebaseFunctions(emulatorHost: Self.emulatorHost, port: 5001)
            FirestoreConfiguration(emulatorHost: Self.emulatorHost)
        } else {
            FirebaseStorageConfiguration()
            FirebaseFunctions()
            FirestoreConfiguration()
        }
        ParticipantAccount()
        FirebaseUpload()
        PendingReportStore()
        StudyEnrollment()
    }

    private func firebaseOptions(using config: AppConfigFile.FirebaseConfigDictionary) -> FirebaseOptions {
        guard let options = FirebaseOptions(config) else {
            AppDiagnostics.configuration.fault("FirebaseOptions could not be created from the configured keys")
            preconditionFailure("Invalid Firebase configuration")
        }
        return options
    }
}


extension FirebaseOptions {
    convenience init?(_ config: AppConfigFile.FirebaseConfigDictionary) {
        let fileManager = FileManager.default
        let tmpUrl = URL.temporaryDirectory.appendingPathComponent("FirebaseConfig", conformingTo: .propertyList)
        try? fileManager.removeItem(at: tmpUrl)
        do {
            try config.asNSDictionary().write(to: tmpUrl)
        } catch {
            AppDiagnostics.configuration.logError(error, context: "Writing temporary Firebase configuration")
            return nil
        }
        defer {
            try? fileManager.removeItem(at: tmpUrl)
        }
        self.init(contentsOfFile: tmpUrl.absoluteURL.path(percentEncoded: false))
    }
}
