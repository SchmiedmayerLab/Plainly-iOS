//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import PlainlyShared
import PlainlyStudyDefinitions
import Testing


struct LongitudinalStudyDefinitionTests {
    private static let longitudinalStudies = (Study.allStudies + Study.previewStudies).filter(\.isLongitudinal)

    @Test
    func demoStudiesAreLongitudinalAndOnlyPreviews() {
        #expect(Study.previewStudies.filter(\.isLongitudinal) == [.longitudinalDemo, .dailyCheckInDemo])
        #expect(Study.allStudies.allSatisfy { !$0.isLongitudinal })
    }

    @Test(arguments: longitudinalStudies)
    func longitudinalStudiesHaveNoGuidedSession(study: Study) {
        #expect(study.tasks.isEmpty)
        #expect(!study.hasInitialQuestionnaire)
        #expect(study.enablingPreviews() == study)
    }

    /// The app looks the document up by its name, so one that is missing would only show when a participant joins.
    @Test(arguments: longitudinalStudies)
    func consentDocumentShipsWithTheApp(study: Study) throws {
        guard let name = study.longitudinal?.consentDocument else {
            return
        }
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 {
            url.deleteLastPathComponent()
        }
        url.append(path: "Plainly/Resources/Consent/\(name).md")
        let consent = try String(contentsOf: url, encoding: .utf8)

        #expect(consent.contains("<signature id="))
    }

    /// Each study runs on its own schedule: the same day is the middle of one and the end of the other.
    @Test
    func studiesKeepTheirOwnSchedules() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let enrolledAt = Date(timeIntervalSince1970: 1_767_225_600)
        func state(of study: Study, onDay day: Int) throws -> (phase: EnrollmentTimeline.Phase, due: [SurveyOccurrence.ID]) {
            let longitudinal = try #require(study.longitudinal)
            let timeline = EnrollmentTimeline(
                enrolledAt: enrolledAt,
                durationInDays: longitudinal.durationInDays,
                wrapUpInDays: longitudinal.wrapUpInDays,
                calendar: calendar
            )
            let date = timeline.startOfDay(day)
            return (timeline.phase(at: date), timeline.outstandingSurveys(longitudinal.surveys, answered: [], at: date).map(\.id))
        }

        let fourWeeks = try state(of: .longitudinalDemo, onDay: 7)
        #expect(fourWeeks.phase == .running)
        #expect(fourWeeks.due == ["baseline-0", "weekly-0", "midweek-0"])

        let oneWeek = try state(of: .dailyCheckInDemo, onDay: 7)
        #expect(oneWeek.phase == .wrappingUp)
        #expect(oneWeek.due == ["closing-0", "daily-7"])
    }
}
