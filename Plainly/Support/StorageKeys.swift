//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2023 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveFoundation
import GroveLLMOpenAI
import PlainlyShared


extension LocalPreferenceKeys {
    // MARK: - Onboarding
    /// Whether the participant went through the onboarding, which then only asks them to join a study when they are in none.
    ///
    /// A single session that ended with the app clears it, since the next person to pick up the device starts over.
    static let onboardingFlowComplete = LocalPreferenceKey<Bool>("onboardingFlow.complete", default: false)

    // MARK: - Longitudinal Studies
    /// The longitudinal study this device was last seen enrolled in.
    ///
    /// The enrollment itself lives on the server; this only lets a launch wait for it rather than flash the onboarding
    /// first.
    static let enrolledStudyId = LocalPreferenceKey<String?>("longitudinal.enrolledStudyId", default: nil)

    // MARK: - Settings
    /// Indicates the limit of resources that should be included in the all resources query
    static let resourceLimit = LocalPreferenceKey<Int>("settings.resourceLimit", default: 250)

    // MARK: - Explanation Detail
    /// Whether the participant has taken over how detailed an answer should be.
    ///
    /// Off by default: a study reads what its own instructions ask for until someone decides otherwise.
    static let explanationLevelEnabled = LocalPreferenceKey<Bool>("chat.explanationLevel.enabled", default: false)
    /// Experimental: a chat study run as a voice conversation; the participant's own choice, kept across sessions.
    static let voiceModeEnabled = LocalPreferenceKey<Bool>("chat.voiceMode.enabled", default: false)
    /// The level the participant chose, kept between sessions so the chat opens the way they left it.
    static let explanationLevel = LocalPreferenceKey<String?>("chat.explanationLevel.selection", default: nil)
}
