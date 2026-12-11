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


struct OnboardingSheet: View {
    @Binding var didComplete: Bool

    var body: some View {
        if !didComplete {
            Color.clear
                .frame(height: 0)
                .sheet(isPresented: !$didComplete) {
                    OnboardingFlow(completedOnboardingFlow: $didComplete)
                        .presentationSizing(.page)
                }
        }
    }
}


/// Displays a multi-step onboarding flow for Plainly.
struct OnboardingFlow: View {
    @Binding var completedOnboardingFlow: Bool
    @Environment(StudyEnrollment.self) private var studyEnrollment: StudyEnrollment?
    @State private var navigationPath = ManagedNavigationStack.Path()

    /// Whether the participant joins a study with a code: not when the app was launched into a study already,
    /// and not without Firebase, which is what checks the code.
    private var asksForEnrollmentCode: Bool {
        guard studyEnrollment != nil else {
            return false
        }
        if case .study(.some) = Plainly.mode {
            return false
        }
        return true
    }
    
    
    var body: some View {
        ManagedNavigationStack(didComplete: $completedOnboardingFlow, path: navigationPath) {
            Welcome()
            Disclaimer()
            if asksForEnrollmentCode {
                EnrollmentCodeStep()
            }
            if HKHealthStore.isHealthDataAvailable() {
                HealthKitPermissions()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(!completedOnboardingFlow)
    }
}


#Preview {
    OnboardingFlow(completedOnboardingFlow: .constant(false))
}
