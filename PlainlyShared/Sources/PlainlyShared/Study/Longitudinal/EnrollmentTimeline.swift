//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

public import Foundation


/// One due date of a ``ScheduledSurvey``.
public struct SurveyOccurrence: Hashable, Sendable, Identifiable {
    public let survey: ScheduledSurvey
    /// Counts the survey's occurrences from `0`; a survey due once only ever has occurrence `0`.
    public let index: Int
    /// When the occurrence became due: the start of its study day.
    public let dueDate: Date
    /// When the next occurrence takes this one's place, or `nil` if this one stays open.
    public let closesAt: Date?

    /// The id the response to this occurrence is stored under, which makes it impossible to answer one twice.
    public var id: String {
        Self.responseId(surveyId: survey.id, index: index)
    }

    /// The id of the response to occurrence `index` of the survey `surveyId`, e.g. `weekly-2`.
    public static func responseId(surveyId: ScheduledSurvey.ID, index: Int) -> String {
        "\(surveyId)-\(index)"
    }
}


/// Where a participant is in a longitudinal study, counted in calendar days from the day they enrolled.
///
/// Days follow the participant's calendar rather than 24-hour periods, so a weekly survey is due on the same
/// weekday every week, however late in the day they enrolled.
public struct EnrollmentTimeline: Hashable, Sendable {
    /// Where the study stands for the participant.
    public enum Phase: Hashable, Sendable {
        /// The study runs, and its chats are open.
        case running
        /// The study ended: its chats are closed, but the participant can still read them and answer a closing survey.
        case wrappingUp
        /// The wrap-up is over too, and with it the participant's time in the study.
        case over
    }

    public let enrolledAt: Date
    /// How many days the study runs; `nil` for no end.
    public let durationInDays: Int?
    /// How many days the wrap-up after the study's end lasts.
    public let wrapUpInDays: Int
    public let calendar: Calendar

    /// When the study ends for this participant, or `nil` if it does not.
    public var endDate: Date? {
        durationInDays.map(startOfDay)
    }

    /// When the wrap-up after the study ends, which is when the participant's time in it is over.
    public var wrapUpEndDate: Date? {
        durationInDays.map { startOfDay($0 + wrapUpInDays) }
    }

    public init(enrolledAt: Date, durationInDays: Int?, wrapUpInDays: Int = 0, calendar: Calendar = .current) {
        self.enrolledAt = enrolledAt
        self.durationInDays = durationInDays
        self.wrapUpInDays = wrapUpInDays
        self.calendar = calendar
    }

    /// The study day `date` falls on: `0` on the day of enrollment.
    public func day(of date: Date) -> Int {
        let components = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: enrolledAt),
            to: calendar.startOfDay(for: date)
        )
        return components.day ?? 0
    }

    /// The first moment of study day `day`.
    public func startOfDay(_ day: Int) -> Date {
        let enrollmentDay = calendar.startOfDay(for: enrolledAt)
        return calendar.date(byAdding: .day, value: day, to: enrollmentDay) ?? enrollmentDay.addingTimeInterval(Double(day) * 86_400)
    }

    /// Whether the study is still running at `date`, which is what keeps its chats open.
    public func isActive(at date: Date) -> Bool {
        phase(at: date) == .running
    }

    /// Where the study stands at `date`.
    public func phase(at date: Date) -> Phase {
        guard let durationInDays else {
            return .running
        }
        let today = day(of: date)
        if today < durationInDays {
            return .running
        }
        return today < durationInDays + wrapUpInDays ? .wrappingUp : .over
    }

    /// Whether a survey can be due on study day `day`: the study's last day still counts, so it can close with one.
    private func isScheduled(onDay day: Int) -> Bool {
        day >= 0 && durationInDays.map { day <= $0 } ?? true
    }
}


extension EnrollmentTimeline {
    /// The occurrence of `survey` that is open at `date`, if any.
    ///
    /// A repeating survey's occurrence stays open until the next one is due; past the study's last occurrence,
    /// that last one stays open.
    public func currentOccurrence(of survey: ScheduledSurvey, at date: Date) -> SurveyOccurrence? {
        let today = day(of: date)
        switch survey.schedule {
        case .once(let dueDay):
            guard today >= dueDay, isScheduled(onDay: dueDay) else {
                return nil
            }
            return SurveyOccurrence(survey: survey, index: 0, dueDate: startOfDay(dueDay), closesAt: nil)
        case let .repeating(interval, firstDay):
            guard interval > 0, today >= firstDay, isScheduled(onDay: firstDay) else {
                return nil
            }
            var index = (today - firstDay) / interval
            if let durationInDays {
                index = min(index, (durationInDays - firstDay) / interval)
            }
            let dueDay = firstDay + index * interval
            let nextDay = dueDay + interval
            return SurveyOccurrence(
                survey: survey,
                index: index,
                dueDate: startOfDay(dueDay),
                closesAt: isScheduled(onDay: nextDay) ? startOfDay(nextDay) : nil
            )
        }
    }

    /// The occurrences open at `date` whose responses are not among `answered`, mandatory ones first.
    ///
    /// Only each survey's current occurrence counts: one that closed without an answer was missed.
    ///
    /// - parameter answered: The ids of the responses on record, as ``SurveyOccurrence/id`` builds them.
    public func outstandingSurveys(
        _ surveys: [ScheduledSurvey],
        answered: Set<String>,
        at date: Date
    ) -> [SurveyOccurrence] {
        surveys
            .compactMap { currentOccurrence(of: $0, at: date) }
            .filter { !answered.contains($0.id) }
            .sorted { lhs, rhs in
                if lhs.survey.isMandatory != rhs.survey.isMandatory {
                    return lhs.survey.isMandatory
                }
                return lhs.dueDate < rhs.dueDate
            }
    }

    /// The next moment after `date` at which any of `surveys` becomes due, so the app knows when to look again.
    public func nextDueDate(of surveys: [ScheduledSurvey], after date: Date) -> Date? {
        let today = day(of: date)
        return surveys
            .compactMap { survey -> Int? in
                let nextDay: Int
                switch survey.schedule {
                case .once(let dueDay):
                    nextDay = dueDay
                case let .repeating(interval, firstDay):
                    guard interval > 0 else {
                        return nil
                    }
                    nextDay = today < firstDay ? firstDay : firstDay + ((today - firstDay) / interval + 1) * interval
                }
                return nextDay > today && isScheduled(onDay: nextDay) ? nextDay : nil
            }
            .min()
            .map(startOfDay)
    }
}
