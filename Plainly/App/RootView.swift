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


/// Decides how Plainly runs: a longitudinal study the participant is enrolled in, or single study sessions.
struct RootView: View {
    @LocalPreference(.onboardingFlowComplete) private var didCompleteOnboarding
    @LocalPreference(.enrolledStudyId) private var lastEnrolledStudyId
    @Environment(ParticipantAccount.self) private var participantAccount: ParticipantAccount?
    @Environment(StudyEnrollment.self) private var studyEnrollment: StudyEnrollment?

    var body: some View {
        VStack {
            if !didCompleteOnboarding {
                EmptyView()
            } else if case .unavailable(let previousUserId) = participantAccount?.state {
                AccountUnavailableView(previousUserId: previousUserId)
            } else if let enrollment = studyEnrollment?.enrollment {
                longitudinalHome(for: enrollment)
            } else if studyEnrollment?.state == .loading && lastEnrolledStudyId != nil {
                // Enrolled at the last launch: wait for the record rather than show the session home in between.
                ProgressView()
            } else if case .study(.some(let studyId)) = Plainly.mode,
                      let study = Study.enrollable(withId: studyId),
                      !study.isLongitudinal {
                StudyHomeView(study: study, userInfo: [:])
            } else {
                StudyHomeView()
            }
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
