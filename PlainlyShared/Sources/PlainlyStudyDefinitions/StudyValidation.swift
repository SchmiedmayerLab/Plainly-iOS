//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveLLMOpenAI
public import PlainlyShared


extension Study {
    /// A problem in a study definition that would surface as incorrect behaviour at runtime.
    public enum ValidationIssue: Hashable, Sendable, CustomStringConvertible {
        /// Two studies share an identifier, so `Study.withId(_:)` can only ever resolve one of them.
        case duplicateStudyId(Study.ID)
        /// Two tasks within a study share an identifier, so answers cannot be routed unambiguously.
        case duplicateTaskId(study: Study.ID, task: Study.Task.ID)
        /// The study pins a model that Plainly does not support.
        case unsupportedModel(study: Study.ID, model: String)
        /// A longitudinal study defines guided tasks or an initial questionnaire, which its chats never present.
        case longitudinalStudyWithSessionContent(study: Study.ID)
        /// Two scheduled surveys share an identifier, so their responses would overwrite each other.
        case duplicateSurveyId(study: Study.ID, survey: ScheduledSurvey.ID)
        /// A scheduled survey's identifier cannot be part of a Firestore document id.
        case invalidSurveyId(study: Study.ID, survey: ScheduledSurvey.ID)
        /// A scheduled survey is never due: it repeats every zero days, or its first day is outside the study.
        case unreachableSurvey(study: Study.ID, survey: ScheduledSurvey.ID)
        /// A longitudinal study's wrap-up is too short: negative, or no day for a survey due the day the study ends.
        case invalidWrapUp(study: Study.ID)

        public var description: String {
            switch self {
            case .duplicateStudyId(let id):
                "Multiple studies use the id '\(id)'."
            case let .duplicateTaskId(study, task):
                "Study '\(study)' uses the task id '\(task)' more than once."
            case let .unsupportedModel(study, model):
                "Study '\(study)' uses the unsupported model '\(model)'."
            case .longitudinalStudyWithSessionContent(let study):
                "Longitudinal study '\(study)' defines tasks or an initial questionnaire, which it never presents."
            case let .duplicateSurveyId(study, survey):
                "Study '\(study)' uses the survey id '\(survey)' more than once."
            case let .invalidSurveyId(study, survey):
                "Study '\(study)' uses the survey id '\(survey)', which must be non-empty and free of '/'."
            case let .unreachableSurvey(study, survey):
                "Survey '\(survey)' of study '\(study)' is never due."
            case .invalidWrapUp(let study):
                "Study '\(study)' needs a wrap-up of at least one day for the survey due the day it ends, and never a negative one."
            }
        }
    }

    /// Checks every bundled study for problems that the type system cannot rule out.
    ///
    /// Run by the test suite and by the `export-config` tool, so a malformed study definition fails
    /// before it can be shipped in a `UserStudyConfig.plist`.
    public static func validateAllStudies() -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        var seenStudyIds: Set<Study.ID> = []

        for study in allStudies + previewStudies {
            if !seenStudyIds.insert(study.id).inserted {
                issues.append(.duplicateStudyId(study.id))
            }
            if !OpenAIPlatformDefinition.ModelType.plainlySupportedModels.contains(study.llmModel) {
                issues.append(.unsupportedModel(study: study.id, model: study.llmModel.rawValue))
            }
            var seenTaskIds: Set<Study.Task.ID> = []
            for task in study.tasks where !seenTaskIds.insert(task.id).inserted {
                issues.append(.duplicateTaskId(study: study.id, task: task.id))
            }
            if let longitudinal = study.longitudinal {
                issues += longitudinalIssues(of: study, longitudinal)
            }
        }
        return issues
    }

    private static func longitudinalIssues(of study: Study, _ longitudinal: Study.Longitudinal) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        if !study.tasks.isEmpty || study.hasInitialQuestionnaire {
            issues.append(.longitudinalStudyWithSessionContent(study: study.id))
        }
        var seenSurveyIds: Set<ScheduledSurvey.ID> = []
        for survey in longitudinal.surveys {
            if !seenSurveyIds.insert(survey.id).inserted {
                issues.append(.duplicateSurveyId(study: study.id, survey: survey.id))
            }
            if survey.id.isEmpty || survey.id.contains("/") {
                issues.append(.invalidSurveyId(study: study.id, survey: survey.id))
            }
            let firstDay = switch survey.schedule {
            case .once(let day):
                day
            case let .repeating(interval, day):
                interval > 0 ? day : -1
            }
            if firstDay < 0 || longitudinal.durationInDays.map({ firstDay > $0 }) == true {
                issues.append(.unreachableSurvey(study: study.id, survey: survey.id))
            }
        }
        let endsWithSurvey = longitudinal.durationInDays.map { lastDay in
            longitudinal.surveys.contains { isDue($0, onDay: lastDay) }
        } ?? false
        if longitudinal.wrapUpInDays < 0 || (endsWithSurvey && longitudinal.wrapUpInDays < 1) {
            issues.append(.invalidWrapUp(study: study.id))
        }
        return issues
    }

    /// Whether `survey` has an occurrence due on study day `day`.
    private static func isDue(_ survey: ScheduledSurvey, onDay day: Int) -> Bool {
        switch survey.schedule {
        case .once(let dueDay):
            dueDay == day
        case let .repeating(interval, firstDay):
            interval > 0 && day >= firstDay && (day - firstDay).isMultiple(of: interval)
        }
    }
}
