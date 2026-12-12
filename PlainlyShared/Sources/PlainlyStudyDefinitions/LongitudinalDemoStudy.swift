//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveQuestionnaire
public import PlainlyShared


extension Study {
    /// Tries out the longitudinal mode: four weeks of free chats, with a baseline, a weekly and an optional survey.
    ///
    /// It carries no clinical meaning; development builds offer it so the enrollment, the consent and the surveys
    /// can be walked through end to end.
    public static var longitudinalDemo: Study {
        Study(
            id: "edu.stanford.plainly.longitudinalDemo",
            title: "Plainly Longitudinal Demo",
            explainer: """
                Over the next four weeks, ask Plainly about your health records whenever you like. \
                Every week, we ask a few questions about how it went.
                """,
            llmModel: .gpt5_5,
            ragEnabled: false,
            summarizeSingleResourcePrompt: nil,
            interpretMultipleResourcesPrompt: nil,
            chatTitleConfig: .studyTitle,
            initialQuestionnaire: nil,
            tasks: [],
            longitudinal: Longitudinal(
                durationInDays: 28,
                wrapUpInDays: 3,
                consentDocument: "LongitudinalDemoConsent",
                surveys: [
                    ScheduledSurvey(
                        id: "baseline",
                        title: "Before You Start",
                        instructions: "A few questions about you before your first chat.",
                        questions: [
                            .scale("How confident are you in understanding your health records?", options: .confidentnessScale),
                            .freeText("What would you most like to understand better about your health?", isOptional: true)
                        ],
                        schedule: .once(onDay: 0),
                        isMandatory: true
                    ),
                    ScheduledSurvey(
                        id: "weekly",
                        title: "Weekly Check-In",
                        instructions: "Tell us how the past week with Plainly went.",
                        questions: [
                            .scale("How often did you use Plainly this week?", options: .frequencyOptions),
                            .scale("How clear were Plainly's explanations this week?", options: .clarityScale),
                            .freeText("Is there anything you would like to tell us about this week?", isOptional: true)
                        ],
                        schedule: .repeating(every: 7, startingOnDay: 7),
                        isMandatory: true
                    ),
                    ScheduledSurvey(
                        id: "midweek",
                        title: "Quick Question",
                        instructions: nil,
                        questions: [
                            .scale("How confident do you feel about your health today?", range: 0...10, labels: [0: "Not at all", 10: "Very"])
                        ],
                        schedule: .repeating(every: 7, startingOnDay: 3),
                        isMandatory: false
                    )
                ]
            )
        )
    }
}
