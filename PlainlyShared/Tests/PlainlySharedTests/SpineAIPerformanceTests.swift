//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import GroveQuestionnaire
import GroveQuestionnaireFHIR
import ModelsR4
@testable import PlainlyShared
import Testing


/// The intake as shipped stays within a frame: its rules are computed once into hidden flags and the engine answers a
/// render from what it remembers, so an answer and the page that follows never hold the main thread past a refresh.
/// The budgets are read on a runner that is slower than a phone: an answer gets three ProMotion frames there, where it
/// takes about one, and a render pass a quarter of one. They count the processor time of the measuring thread, which
/// leaves out the time it waits for a processor on a busy runner; all of the measured work runs on that thread.
@Suite
struct SpineAIPerformanceTests {
    private static let snomed = "http://snomed.info/sct"
    private static let yes = "\(snomed)|373066001"
    private static let answeredNo = "\(snomed)|373067005"
    /// A frame on a ProMotion display, the shortest the main thread gets between two renders.
    private static let frame = Swift.Duration.milliseconds(1000.0 / 120)
    /// The triage answered with nothing that flags, then one more answer per step, the way a participant goes on.
    private static let steps: [[String: [String]]] = [
        ["1.1": ["https://spineai.stanford.edu/CodeSystem/primary-symptom|low-back-only"]],
        ["1.3": [answeredNo]],
        ["1.4": [answeredNo]],
        ["1.5": [answeredNo]],
        ["1.6": ["https://spineai.stanford.edu/CodeSystem/neurologic-emergency|none"]],
        ["1.9": [yes]]
    ]

    private static func questionnaire() throws -> GroveQuestionnaire.Questionnaire {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 {
            url.deleteLastPathComponent()
        }
        url.append(path: "Plainly/Resources/Questionnaires/SpineAI_InitialSurvey.json")
        let resource = try JSONDecoder().decode(ModelsR4.Questionnaire.self, from: Data(contentsOf: url))
        return try GroveQuestionnaire.Questionnaire(resource, clock: .live(in: .current))
    }


    /// One pass over every task, the way a page asks on each render; a condition the helper cannot judge counts as hidden.
    @discardableResult
    private static func pass(over responses: QuestionnaireResponses) -> Int {
        responses.questionnaire.sections.flatMap(\.tasks).count { (try? ScreeningAnswers.isEnabled($0, in: responses)) ?? false }
    }

    /// The least processor time the work took, trying again while it is over the budget; only work that is
    /// too slow in every try stays over it.
    private static func leastProcessorTime(within budget: Swift.Duration, of work: () throws -> Void) rethrows -> Swift.Duration {
        var least = Swift.Duration.seconds(Int64.max)
        for _ in 0..<50 where least >= budget {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            try work()
            least = min(least, .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
        }
        return least
    }

    @Test
    func aRenderPassIsQuick() throws {
        let questionnaire = try Self.questionnaire()
        let responses = try ScreeningAnswers.responses(to: questionnaire, choosing: Self.steps[0])
        Self.pass(over: responses)
        let budget = Self.frame / 4
        let steady = Self.leastProcessorTime(within: budget * 20) {
            for _ in 0..<20 {
                Self.pass(over: responses)
            }
        } / 20
        #expect(steady < budget, "a render pass took \(steady)")
    }

    /// Every step restores the answers so far plus one, which recomputes every flag and the outcome, and renders once.
    @Test
    func anAnswerReachesTheNextRenderWithinAFrame() throws {
        let questionnaire = try Self.questionnaire()
        var answers: [String: [String]] = [:]
        Self.pass(over: try ScreeningAnswers.responses(to: questionnaire, choosing: answers))
        for step in Self.steps {
            answers.merge(step) { _, new in new }
            let budget = Self.frame * 3
            let perAnswer = try Self.leastProcessorTime(within: budget) {
                Self.pass(over: try ScreeningAnswers.responses(to: questionnaire, choosing: answers))
            }
            #expect(perAnswer < budget, "answering \(step.keys.sorted()) and rendering took \(perAnswer)")
        }
    }
}
