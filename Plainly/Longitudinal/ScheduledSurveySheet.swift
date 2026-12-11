//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveQuestionnaire
import GroveQuestionnaireUI
import PlainlyShared
import SwiftUI


/// Asks one occurrence of a longitudinal study's survey, and stores the answers under the participant's account.
///
/// A mandatory survey can still be closed: the chats simply stay locked until it is answered.
struct ScheduledSurveySheet: View {
    let occurrence: SurveyOccurrence
    let data: ParticipantStudyData

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var startedAt = Date.now

    var body: some View {
        QuestionnaireSheet(questionnaire, completionStepConfig: .disable) { result in
            switch result {
            case .completed(let responses):
                // Throwing leaves the participant on their answers, with the failure reported, to try again.
                try await data.submit(responses, for: occurrence, startedAt: startedAt, locale: locale)
                dismiss()
            case .cancelled:
                dismiss()
            }
        }
        .interactiveDismissDisabled()
    }

    private var questionnaire: Questionnaire {
        let survey = occurrence.survey
        // Titled once, by the survey; the section would repeat the same title right below it.
        return Study.Task(id: survey.id, title: nil, instructions: survey.instructions, questions: survey.questions)
            .questionnaire(title: survey.title)
    }
}
