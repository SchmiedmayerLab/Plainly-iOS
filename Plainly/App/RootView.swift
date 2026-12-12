//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveFoundation
import PlainlyShared
import PlainlyStudyDefinitions
import SwiftUI


/// Decides how Plainly runs: a longitudinal study the participant is enrolled in, a single session they started, or
/// the onboarding, which is where they join either.
struct RootView: View {
    @LocalPreference(.onboardingFlowComplete) private var didCompleteOnboarding
    @LocalPreference(.enrolledStudyId) private var lastEnrolledStudyId
    @Environment(ParticipantAccount.self) private var participantAccount: ParticipantAccount?
    @Environment(StudyEnrollment.self) private var studyEnrollment: StudyEnrollment?
    @Environment(FHIRInterpretationModule.self) private var interpretationModule

    var body: some View {
        content
            .overlay {
                OnboardingSheet(didComplete: $didCompleteOnboarding, isPresented: needsOnboarding)
            }
            .coversAppWhileOffline()
    }

    @ViewBuilder private var content: some View {
        if needsOnboarding {
            // The onboarding covers everything until it is done and the participant is in a study.
            Color.clear
        } else if case .unavailable(let previousUserId) = participantAccount?.state {
            AccountUnavailableView(previousUserId: previousUserId)
        } else if let study = Plainly.launchSingleSessionStudy {
            // The launch mode wins over everything the participant chose.
            StudyHomeView(study: study, userInfo: [:])
        } else if let enrollment = studyEnrollment?.enrollment {
            longitudinalHome(for: enrollment)
        } else if interpretationModule.currentStudy != nil {
            StudyHomeView()
        } else {
            // Enrolled at the last launch: wait for the record rather than show the onboarding in between.
            ProgressView()
        }
    }

    /// Whether the onboarding shows: until the participant went through it, and whenever they are in no study.
    private var needsOnboarding: Bool {
        // A longitudinal participant whose account went missing can only be helped by the study team.
        if case .unavailable = participantAccount?.state {
            return false
        }
        return !didCompleteOnboarding || needsStudy
    }

    /// Whether the participant is in no study, which only the onboarding's last step changes.
    private var needsStudy: Bool {
        if Plainly.launchSingleSessionStudy != nil || interpretationModule.currentStudy != nil {
            return false
        }
        switch studyEnrollment?.state {
        case .enrolled:
            return false
        case .loading:
            return lastEnrolledStudyId == nil
        case .notEnrolled, nil:
            return true
        }
    }

    @ViewBuilder
    private func longitudinalHome(for enrollment: Enrollment) -> some View {
        if let study = Study.enrollable(withId: enrollment.studyId), study.isLongitudinal {
            LongitudinalHomeView(study: study, enrollment: enrollment)
                .id(enrollment)
        } else {
            ContentUnavailableView(
                "LONGITUDINAL_UNKNOWN_STUDY_TITLE",
                systemImage: "arrow.down.app",
                description: Text("LONGITUDINAL_UNKNOWN_STUDY_DESCRIPTION")
            )
        }
    }
}
