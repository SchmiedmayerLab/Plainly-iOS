//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

public import Foundation
public import GroveLLMOpenAI
public import struct ModelsR4.Questionnaire


/// The definition of a study: its tasks, the prompts that frame them, and how it is reported.
public struct Study: Identifiable, Hashable, Sendable {
    public enum ChatTitleConfig: String, Hashable, Codable, Sendable {
        case `default`
        case studyTitle
    }

    /// How participants talk to the assistant: by typing, or by voice on top of the same chat.
    public enum InteractionMode: String, Hashable, Codable, Sendable {
        case chat
        case voice
    }

    /// The Firebase function that serves chat responses unless a study opts into another one.
    public static let defaultChatFunctionName = "chat"
    
    /// The survey's unique identifier.
    public let id: String
    /// The survey's title.
    public let title: String
    /// A brief explainer detailing what the survey does.
    public let explainer: String
    /// The identifier of the model used to generate the study's chat responses.
    ///
    /// The inference backend resolves the provider and endpoint from this identifier, so it is not
    /// restricted to models served by OpenAI itself.
    public let llmModel: LLMOpenAIParameters.ModelType
    /// Whether responses should be augmented with retrieval over the study's knowledge base.
    public let ragEnabled: Bool
    /// How the study's survey answers are represented in its report.
    public let reportFormat: StudyReportFormat
    /// The name of the Firebase function that generates the study's chat responses.
    ///
    /// May carry query items, e.g. `chat?verbose=true`; they are merged into the callable's name.
    public let chatFunctionName: String

    public let summarizeSingleResourcePrompt: FHIRPrompt
    public let interpretMultipleResourcesPrompt: FHIRPrompt
    
    public let chatTitleConfig: ChatTitleConfig

    /// The level of detail the study starts participants on, when it lets them set one at all.
    ///
    /// `nil` keeps the control out of the chat: a study that does not ask about comprehension gains nothing
    /// from a setting that adds variance to what its participants read.
    public private(set) var defaultExplanationLevel: ExplanationLevel?
    /// Whether the model may draw images in its answers. Off unless the study asks for it.
    public private(set) var generatesImages: Bool
    /// Whether participants may add photos and files to their messages. Off unless the study asks for it.
    public private(set) var allowsAttachments: Bool
    /// How participants converse: typed chat, or a realtime voice session layered on that same chat.
    public private(set) var interactionMode: InteractionMode
    /// What the voice says on its own in voice mode.
    public let voicePrompts: VoicePrompts
    /// What the study tries out before participants see it; applied by ``enablingPreviews()``.
    public let previews: Previews
    /// Where screening sends a participant whose symptoms need attention; emergency services when `nil`.
    public let urgentCare: UrgentCare?
    /// Whom the chat sends a participant to when the safety check flags it.
    public let safetySupport: SafetySupport
    /// How the study runs over weeks, for a study participants stay enrolled in; `nil` for a single session.
    ///
    /// A longitudinal study has no guided tasks: participants start chats whenever they like, and answer the
    /// study's scheduled surveys outside of any chat.
    public private(set) var longitudinal: Longitudinal?

    /// Whether participants stay enrolled over a period of time rather than taking part in one session.
    public var isLongitudinal: Bool {
        longitudinal != nil
    }
    
    /// Initial Questionnaire that should be asked before the user enters the chat view.
    private let _initialQuestionnaire: String?

    /// Whether the study presents an initial questionnaire before starting a session.
    public var hasInitialQuestionnaire: Bool {
        _initialQuestionnaire != nil
    }
    
    /// The tasks that make up this survey
    public let tasks: [Task]
    
    
    /// Creates a single-session study, which guides participants through its tasks.
    public init(
        id: String,
        title: String,
        explainer: String,
        llmModel: LLMOpenAIParameters.ModelType,
        ragEnabled: Bool,
        summarizeSingleResourcePrompt: FHIRPrompt?,
        interpretMultipleResourcesPrompt: FHIRPrompt?,
        chatTitleConfig: ChatTitleConfig,
        initialQuestionnaire: String?,
        tasks: [Task],
        chatFunctionName: String = Study.defaultChatFunctionName,
        defaultExplanationLevel: ExplanationLevel? = nil,
        generatesImages: Bool = false,
        allowsAttachments: Bool = false,
        interactionMode: InteractionMode = .chat,
        voicePrompts: VoicePrompts = .default,
        previews: Previews = .init(),
        urgentCare: UrgentCare? = nil,
        safetySupport: SafetySupport = .unitedStates,
        reportFormat: StudyReportFormat = .questionnaireResponse
    ) {
        self.id = id
        self.title = title
        self.explainer = explainer
        self.llmModel = llmModel
        self.ragEnabled = ragEnabled
        self.reportFormat = reportFormat
        self.chatFunctionName = chatFunctionName
        self.summarizeSingleResourcePrompt = summarizeSingleResourcePrompt ?? .summarizeSingleFHIRResourceDefaultPrompt
        self.interpretMultipleResourcesPrompt = interpretMultipleResourcesPrompt ?? .interpretMultipleResourcesDefaultPrompt
        self.chatTitleConfig = chatTitleConfig
        self.defaultExplanationLevel = defaultExplanationLevel
        self.generatesImages = generatesImages
        self.allowsAttachments = allowsAttachments
        self.interactionMode = interactionMode
        self.voicePrompts = voicePrompts
        self.previews = previews
        self.urgentCare = urgentCare
        self.safetySupport = safetySupport
        self._initialQuestionnaire = initialQuestionnaire
        self.tasks = tasks
    }

    /// Creates a longitudinal study, which participants stay enrolled in and chat in whenever they like.
    ///
    /// Takes only what its chats use: the rest of a study is about a guided session, which a longitudinal one never has.
    public init(
        id: String,
        title: String,
        explainer: String,
        llmModel: LLMOpenAIParameters.ModelType,
        ragEnabled: Bool,
        summarizeSingleResourcePrompt: FHIRPrompt?,
        interpretMultipleResourcesPrompt: FHIRPrompt?,
        longitudinal: Longitudinal,
        chatFunctionName: String = Study.defaultChatFunctionName,
        safetySupport: SafetySupport = .unitedStates
    ) {
        self.init(
            id: id,
            title: title,
            explainer: explainer,
            llmModel: llmModel,
            ragEnabled: ragEnabled,
            summarizeSingleResourcePrompt: summarizeSingleResourcePrompt,
            interpretMultipleResourcesPrompt: interpretMultipleResourcesPrompt,
            chatTitleConfig: .studyTitle,
            initialQuestionnaire: nil,
            tasks: [],
            chatFunctionName: chatFunctionName,
            safetySupport: safetySupport
        )
        self.longitudinal = longitudinal
    }
    
    
    /// The study with its previews switched on, for simulators and development deployments.
    public func enablingPreviews() -> Study {
        var study = self
        study.defaultExplanationLevel = previews.defaultExplanationLevel ?? defaultExplanationLevel
        study.generatesImages = generatesImages || previews.generatesImages
        study.allowsAttachments = allowsAttachments || previews.allowsAttachments
        study.interactionMode = previews.interactionMode ?? interactionMode
        return study
    }

    /// Resolves the initial questionnaire resource without loading or decoding it.
    public func initialQuestionnaireURL(in bundle: Bundle) throws -> URL? {
        guard let initialQuestionnaire = _initialQuestionnaire else {
            return nil
        }

        guard let url = bundle.url(forResource: initialQuestionnaire, withExtension: "json") else {
            throw NSError(domain: "edu.stanford.plainly.shared", code: 0, userInfo: [
                NSLocalizedDescriptionKey: "Unable to find resource '\(initialQuestionnaire).json'"
            ])
        }
        return url
    }

    /// Loads and decodes the initial questionnaire, if one is configured for the study.
    public func initialQuestionnaire(from bundle: Bundle) throws -> Questionnaire? {
        guard let url = try initialQuestionnaireURL(in: bundle) else {
            return nil
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(Questionnaire.self, from: data)
    }
}


extension Study {
    /// Features a study offers only where they are being tried: in simulators and development deployments.
    public struct Previews: Hashable, Sendable {
        public let defaultExplanationLevel: ExplanationLevel?
        public let generatesImages: Bool
        public let allowsAttachments: Bool
        public let interactionMode: InteractionMode?

        public init(
            defaultExplanationLevel: ExplanationLevel? = nil,
            generatesImages: Bool = false,
            allowsAttachments: Bool = false,
            interactionMode: InteractionMode? = nil
        ) {
            self.defaultExplanationLevel = defaultExplanationLevel
            self.generatesImages = generatesImages
            self.allowsAttachments = allowsAttachments
            self.interactionMode = interactionMode
        }
    }
}


extension Study {
    /// A service that evaluates a participant urgently, such as a clinic's line.
    public struct UrgentCare: Hashable, Sendable {
        public let name: String
        /// The number as participants read it, e.g. `(650) 725-5905`.
        public let phoneNumber: String

        /// The number to dial.
        public var phoneURL: URL? {
            URL(string: "tel:" + phoneNumber.filter(\.isNumber))
        }

        public init(name: String, phoneNumber: String) {
            self.name = name
            self.phoneNumber = phoneNumber
        }
    }
}
