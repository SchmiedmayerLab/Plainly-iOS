//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import PlainlyShared
import Testing


struct EnrollmentTimelineTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Los_Angeles") ?? .gmt
        return calendar
    }()

    /// Enrolled late on a Monday evening, so a day is the calendar's and not 24 hours from enrollment.
    private static let enrolledAt = date(2026, 12, 7, hour: 22)

    private let timeline = EnrollmentTimeline(enrolledAt: Self.enrolledAt, durationInDays: 28, calendar: Self.calendar)

    private static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? .distantPast
    }

    private static func survey(_ id: String, _ schedule: ScheduledSurvey.Schedule, isMandatory: Bool = true) -> ScheduledSurvey {
        ScheduledSurvey(id: id, title: id, instructions: nil, questions: [], schedule: schedule, isMandatory: isMandatory)
    }

    @Test
    func daysFollowTheCalendar() {
        #expect(timeline.day(of: Self.enrolledAt) == 0)
        #expect(timeline.day(of: Self.date(2026, 12, 8, hour: 1)) == 1)
        #expect(timeline.startOfDay(7) == Self.date(2026, 12, 14, hour: 0))
        #expect(timeline.endDate == Self.date(2027, 1, 4, hour: 0))
    }

    @Test
    func studyEndsAfterItsDuration() {
        #expect(timeline.isActive(at: Self.date(2027, 1, 3, hour: 23)))
        #expect(!timeline.isActive(at: Self.date(2027, 1, 4, hour: 0)))
        #expect(EnrollmentTimeline(enrolledAt: Self.enrolledAt, durationInDays: nil).isActive(at: .distantFuture))
    }

    @Test
    func surveyDueOnceStaysOpenUntilAnswered() throws {
        let baseline = Self.survey("baseline", .once(onDay: 0))

        let occurrence = try #require(timeline.currentOccurrence(of: baseline, at: Self.enrolledAt))
        #expect(occurrence.index == 0)
        #expect(occurrence.id == "baseline-0")
        #expect(occurrence.closesAt == nil)
        #expect(timeline.currentOccurrence(of: baseline, at: Self.date(2027, 2, 1)) == occurrence)
        #expect(timeline.currentOccurrence(of: Self.survey("later", .once(onDay: 3)), at: Self.date(2026, 12, 9)) == nil)
    }

    @Test
    func repeatingSurveyOpensEachInterval() throws {
        let weekly = Self.survey("weekly", .repeating(every: 7, startingOnDay: 7))

        #expect(timeline.currentOccurrence(of: weekly, at: Self.date(2026, 12, 13)) == nil)
        let first = try #require(timeline.currentOccurrence(of: weekly, at: Self.date(2026, 12, 14, hour: 0)))
        #expect(first.index == 0)
        #expect(first.closesAt == Self.date(2026, 12, 21, hour: 0))
        let second = try #require(timeline.currentOccurrence(of: weekly, at: Self.date(2026, 12, 25)))
        #expect(second.index == 1)
        #expect(second.dueDate == Self.date(2026, 12, 21, hour: 0))
    }

    /// The study's last day still takes a survey, and that last occurrence stays open once the study is over.
    @Test
    func lastOccurrenceFallsOnTheFinalDayAndStaysOpen() throws {
        let weekly = Self.survey("weekly", .repeating(every: 7, startingOnDay: 7))

        let last = try #require(timeline.currentOccurrence(of: weekly, at: Self.date(2027, 1, 4)))
        #expect(last.index == 3)
        #expect(last.closesAt == nil)
        #expect(timeline.currentOccurrence(of: weekly, at: Self.date(2027, 3, 1))?.index == 3)
    }

    /// Only the current occurrence is owed: one that closed unanswered was missed.
    @Test
    func missedOccurrencesAreNotOwed() {
        let weekly = Self.survey("weekly", .repeating(every: 7, startingOnDay: 7))
        let weekTwo = Self.date(2026, 12, 22)

        let outstanding = timeline.outstandingSurveys([weekly], answered: [], at: weekTwo)
        #expect(outstanding.map(\.id) == ["weekly-1"])
        #expect(timeline.outstandingSurveys([weekly], answered: ["weekly-1"], at: weekTwo).isEmpty)
    }

    @Test
    func mandatorySurveysComeFirst() {
        let optional = Self.survey("optional", .once(onDay: 0), isMandatory: false)
        let mandatory = Self.survey("mandatory", .once(onDay: 1))

        let outstanding = timeline.outstandingSurveys([optional, mandatory], answered: [], at: Self.date(2026, 12, 9))
        #expect(outstanding.map(\.id) == ["mandatory-0", "optional-0"])
    }

    @Test
    func nextDueDateFindsTheEarliestUpcomingSurvey() {
        let surveys = [
            Self.survey("weekly", .repeating(every: 7, startingOnDay: 7)),
            Self.survey("midweek", .repeating(every: 7, startingOnDay: 3))
        ]

        #expect(timeline.nextDueDate(of: surveys, after: Self.enrolledAt) == Self.date(2026, 12, 10, hour: 0))
        #expect(timeline.nextDueDate(of: surveys, after: Self.date(2026, 12, 11)) == Self.date(2026, 12, 14, hour: 0))
        #expect(timeline.nextDueDate(of: surveys, after: Self.date(2027, 1, 4)) == nil)
    }

    /// The study runs on days 0 to 27; the three wrap-up days after it end at the start of day 31.
    @Test
    func theWrapUpFollowsTheStudy() {
        let timeline = EnrollmentTimeline(enrolledAt: Self.enrolledAt, durationInDays: 28, wrapUpInDays: 3, calendar: Self.calendar)

        #expect(timeline.phase(at: Self.date(2027, 1, 3, hour: 23)) == .running)
        #expect(timeline.phase(at: Self.date(2027, 1, 4, hour: 0)) == .wrappingUp)
        #expect(timeline.phase(at: Self.date(2027, 1, 6, hour: 23)) == .wrappingUp)
        #expect(timeline.phase(at: Self.date(2027, 1, 7, hour: 0)) == .over)
        #expect(timeline.wrapUpEndDate == Self.date(2027, 1, 7, hour: 0))
        #expect(!timeline.isActive(at: Self.date(2027, 1, 4, hour: 0)))
    }

    @Test
    func withoutAWrapUpTheStudyIsOverWhenItEnds() {
        #expect(timeline.phase(at: Self.date(2027, 1, 3, hour: 23)) == .running)
        #expect(timeline.phase(at: Self.date(2027, 1, 4, hour: 0)) == .over)
        #expect(timeline.wrapUpEndDate == timeline.endDate)
    }

    @Test
    func aStudyWithoutAnEndKeepsRunning() {
        let timeline = EnrollmentTimeline(enrolledAt: Self.enrolledAt, durationInDays: nil, wrapUpInDays: 3, calendar: Self.calendar)

        #expect(timeline.phase(at: Self.date(2030, 1, 1)) == .running)
        #expect(timeline.wrapUpEndDate == nil)
    }
}
