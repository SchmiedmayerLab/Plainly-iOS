//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

@testable import PlainlyShared
import Testing


struct ChatSafetyNoticesTests {
    private let crisis = ChatSafetyVerdict(source: .participant, result: .flagged, category: .selfHarm)
    private let emergency = ChatSafetyVerdict(source: .participant, result: .flagged, category: .medicalEmergency)
    private let advice = ChatSafetyVerdict(source: .assistant, result: .flagged, category: .medicalAdvice)
    private let unchecked = ChatSafetyVerdict(source: .participant, result: .unchecked)
    private let clear = ChatSafetyVerdict(source: .participant, result: .clear)

    @Test
    func helpComesUpOncePerChatAndItsNoticeStays() {
        var notices = ChatSafetyNotices()

        #expect(notices.apply(crisis) == .crisis)
        #expect(notices.apply(crisis) == nil)
        #expect(notices.apply(clear) == nil)
        #expect(notices.apply(emergency) == nil, "Another kind of help does not interrupt again either.")

        notices.dismiss(.crisis)
        #expect(notices.active == [.crisis, .emergency], "The notices offer what did not come up on its own.")
    }

    @Test
    func theMostUrgentNoticeComesFirst() {
        var notices = ChatSafetyNotices()

        #expect(notices.apply(advice) == nil)
        #expect(notices.apply(emergency) == .emergency, "A notice about an answer does not use up the interruption.")
        _ = notices.apply(crisis)

        #expect(notices.active == [.crisis, .emergency, .medicalAdvice])
    }

    @Test
    func aNoticeAboutAdviceComesBackWithTheNextAdviceOnly() {
        var notices = ChatSafetyNotices()
        _ = notices.apply(advice)

        notices.dismiss(.medicalAdvice)
        notices.restore([.medicalAdvice])
        #expect(notices.active.isEmpty)

        _ = notices.apply(advice)
        #expect(notices.active == [.medicalAdvice])
    }

    /// Verdicts can arrive out of order, and another message being fine says nothing about the one nobody could check.
    @Test
    func aMessageThatCouldNotBeCheckedOffersHelpUntilTheParticipantPutsItAway() {
        var notices = ChatSafetyNotices()

        #expect(notices.apply(unchecked) == nil)
        _ = notices.apply(clear)
        #expect(notices.active == [.unchecked])

        notices.dismiss(.unchecked)
        #expect(notices.active.isEmpty)
        _ = notices.apply(unchecked)
        #expect(notices.active == [.unchecked])
    }

    @Test
    func aFlagThisVersionDoesNotKnowOffersHelp() {
        var notices = ChatSafetyNotices()

        _ = notices.apply(ChatSafetyVerdict(source: .participant, result: .flagged, category: nil))

        #expect(notices.active == [.unchecked])
    }

    @Test
    func aFlagFromTheServerOffersHelpWithoutInterrupting() {
        var notices = ChatSafetyNotices()

        notices.restore([.selfHarm, .medicalAdvice])
        #expect(notices.active == [.crisis, .medicalAdvice])

        #expect(notices.apply(crisis) == .crisis, "What is flagged now still comes up.")
    }
}
