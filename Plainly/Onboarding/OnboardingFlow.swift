//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2023 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveFoundation
import GroveHealthKit
import GroveViews
import SwiftUI


/// Presents the onboarding over everything else for as long as it is needed.
struct OnboardingSheet: View {
    @Binding var didComplete: Bool
    let isPresented: Bool

    var body: some View {
        Color.clear
            .frame(height: 0)
            // Only the participant joining a study or finishing the onboarding closes it, never a swipe.
            .sheet(isPresented: Binding(get: { isPresented }, set: { _ in })) {
                OnboardingFlow(completedOnboardingFlow: $didComplete)
                    .presentationSizing(.page)
            }
    }
}


/// Displays a multi-step onboarding flow for Plainly.
///
/// The participant goes through the welcome, the disclaimer and the health records once, and ends at joining a
/// study, which they come back to whenever they are in none: a single session ends with the app.
struct OnboardingFlow: View {
    @Binding var completedOnboardingFlow: Bool
    @State private var navigationPath = ManagedNavigationStack.Path()
    /// Whether the steps before joining a study come first, which they do until the participant went through them.
    @State private var introduces: Bool

    var body: some View {
        ManagedNavigationStack(didComplete: $completedOnboardingFlow, path: navigationPath) {
            if introduces {
                Welcome()
                Disclaimer()
                // Before joining, which is where single sessions and longitudinal studies part ways.
                if HKHealthStore.isHealthDataAvailable() {
                    HealthKitPermissions()
                }
            }
            // A launch for a single-session study opens it right away; there is nothing to join.
            if Plainly.launchSingleSessionStudy == nil {
                JoinStudyStep()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled()
    }

    init(completedOnboardingFlow: Binding<Bool>) {
        _completedOnboardingFlow = completedOnboardingFlow
        _introduces = State(initialValue: !completedOnboardingFlow.wrappedValue)
    }
}


#Preview {
    OnboardingFlow(completedOnboardingFlow: .constant(false))
}
