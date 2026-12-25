//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Grove
import Network
import Observation


/// Whether the device can reach the internet, which Plainly needs for everything it does.
///
/// Enrollment, consent, chats and surveys all go through the study's server, and the app does not try to work without
/// it. A short drop, such as moving from Wi-Fi to cellular data, does not count as being offline.
@MainActor
@Observable
final class Connectivity: Module, EnvironmentAccessible, Sendable {
    /// How long the connection has to be gone before the app stops.
    private static let gracePeriod: Duration = .seconds(2)

    /// Assumed until the first answer from the system, so a launch does not flash the offline notice.
    private(set) var isOnline = true

    @ObservationIgnored private let monitor = NWPathMonitor()
    @ObservationIgnored private var offlineTask: Task<Void, Never>?

    func configure() {
        if FeatureFlags.simulateOffline {
            isOnline = false
            return
        }
        monitor.pathUpdateHandler = { [weak self] path in
            let isSatisfied = path.status == .satisfied
            MainActor.assumeIsolated {
                self?.update(isSatisfied: isSatisfied)
            }
        }
        monitor.start(queue: .main)
    }

    private func update(isSatisfied: Bool) {
        offlineTask?.cancel()
        guard !isSatisfied else {
            isOnline = true
            return
        }
        offlineTask = Task {
            try? await Task.sleep(for: Self.gracePeriod)
            guard !Task.isCancelled else {
                return
            }
            isOnline = false
        }
    }
}
