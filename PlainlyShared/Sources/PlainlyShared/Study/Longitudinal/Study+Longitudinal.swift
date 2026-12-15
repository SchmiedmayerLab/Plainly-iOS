//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

public import GroveQuestionnaire


/// A set of questions a longitudinal study asks on a schedule, outside of any chat.
public struct ScheduledSurvey: Identifiable, Hashable, Sendable {
    /// When a survey is due, in calendar days counted from the day the participant enrolled.
    public enum Schedule: Hashable, Sendable {
        /// Due once, on the given day; `onDay: 0` asks right after enrolling.
        case once(onDay: Int)
        /// Due every `every` days, starting on `startingOnDay`, for as long as the study runs.
        ///
        /// Each occurrence stays open until the next one is due; one that was not answered by then counts as
        /// missed and is never asked again.
        case repeating(every: Int, startingOnDay: Int)
    }

    /// Identifies the survey; it is part of every response's document id, so it must not contain `/`.
    public let id: String
    public let title: String
    /// Shown above the questions.
    public let instructions: String?
    public let questions: [Questionnaire.Task]
    public let schedule: Schedule
    /// Whether the participant has to answer before they can chat again.
    ///
    /// An optional survey is offered, and can be put off; a mandatory one locks every chat until it is answered.
    public let isMandatory: Bool

    /// The survey as a task, so it is presented and reported like a session study's questions.
    public var task: Study.Task {
        Study.Task(id: id, title: title, instructions: instructions, questions: questions)
    }

    public init(
        id: String,
        title: String,
        instructions: String?,
        questions: [Questionnaire.Task],
        schedule: Schedule,
        isMandatory: Bool
    ) {
        self.id = id
        self.title = title
        self.instructions = instructions
        self.questions = questions
        self.schedule = schedule
        self.isMandatory = isMandatory
    }
}


extension Study {
    /// How a study runs when participants stay enrolled in it over a period of time.
    ///
    /// Participants join with an enrollment code, sign the study's consent in the app, and from then on start
    /// chats whenever they like. Chats and survey answers are kept in Firestore under the participant's
    /// anonymous account, so the app only ever shows what the server holds.
    public struct Longitudinal: Hashable, Sendable {
        /// How many calendar days a participant takes part, counted from the day they enrolled; `nil` for no end.
        ///
        /// The study runs on days `0..<durationInDays`. Chats close once it ends, but a survey scheduled on the
        /// last day, such as a closing questionnaire, can still be answered.
        public let durationInDays: Int?
        /// How many days after the study ends participants can still read their chats and answer a closing survey.
        ///
        /// The app then thanks them and offers to finalize their participation; once the wrap-up is over, it signs
        /// them out and starts over. A study that ends with a survey needs at least one day for it.
        public let wrapUpInDays: Int
        /// The name of the study's consent document, a Markdown file in the app bundle, without its extension.
        ///
        /// `nil` for a study whose consent is collected outside the app; its enrollment codes then have to be issued with
        /// `--consent-outside-app`, or the server turns participants away for want of a signed form.
        public let consentDocument: String?
        /// The surveys participants answer outside of any chat.
        public let surveys: [ScheduledSurvey]

        public init(durationInDays: Int?, wrapUpInDays: Int, consentDocument: String?, surveys: [ScheduledSurvey]) {
            self.durationInDays = durationInDays
            self.wrapUpInDays = wrapUpInDays
            self.consentDocument = consentDocument
            self.surveys = surveys
        }
    }
}
