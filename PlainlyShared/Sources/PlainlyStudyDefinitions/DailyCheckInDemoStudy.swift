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
    /// Tries out a short longitudinal study next to ``longitudinalDemo``: one week of free chats, an optional survey
    /// every day, and a required one once the week is over.
    ///
    /// It carries no clinical meaning; development builds offer it so two longitudinal studies can be walked through
    /// side by side.
    public static var dailyCheckInDemo: Study {
        Study(
            id: "edu.stanford.plainly.dailyCheckInDemo",
            title: "Daily Check-In Demo",
            explainer: """
                For one week, ask Plainly about your health records whenever you like. \
                You can tell us every day how it is going, and we ask a few questions once the week is over.
                """,
            llmModel: .gpt5_5,
            ragEnabled: false,
            summarizeSingleResourcePrompt: nil,
            interpretMultipleResourcesPrompt: nil,
            longitudinal: Longitudinal(
                durationInDays: 7,
                wrapUpInDays: 2,
                consentDocument: "DailyCheckInDemoConsent",
                surveys: [
                    ScheduledSurvey(
                        id: "daily",
                        title: "Daily Check-In",
                        instructions: nil,
                        questions: [
                            .scale("How confident do you feel about your health today?", range: 0...10, labels: [0: "Not at all", 10: "Very"])
                        ],
                        schedule: .repeating(every: 1, startingOnDay: 0),
                        isMandatory: false
                    ),
                    ScheduledSurvey(
                        id: "closing",
                        title: "Looking Back",
                        instructions: "A few questions about your week with Plainly.",
                        questions: [
                            .scale("How effective was Plainly at answering your health questions?", options: .effectivenessScale),
                            .freeText("What would have made Plainly more useful to you?", isOptional: true)
                        ],
                        schedule: .once(onDay: 7),
                        isMandatory: true
                    )
                ]
            )
        )
    }
}
