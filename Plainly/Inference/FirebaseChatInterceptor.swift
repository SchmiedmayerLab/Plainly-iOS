//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2023 Stanford University
//
// SPDX-License-Identifier: MIT
//

import FirebaseFunctions
import Foundation
import Grove
import HTTPTypes
import OpenAPIRuntime
import PlainlyShared


/// Redirects the OpenAI client's Responses API requests to the Firebase chat function.
///
/// The app never holds inference credentials: the request body built by `GroveLLMOpenAI` is forwarded
/// verbatim to the function, which resolves the provider and endpoint from the model identifier.
///
/// The function also checks what the participant wrote and the answer to it, and sends its verdicts between the answer's
/// own events. They are taken out of the stream here and handed to ``ChatSafety``.
@Observable
final class FirebaseChatInterceptor: Module, EnvironmentAccessible, ClientMiddleware, @unchecked Sendable {
    private typealias FirebaseChatCallable = Callable<ChatFunctionRequest, StreamResponse<String?, String?>>
    private typealias FirebaseResponseCallable = Callable<ChatFunctionRequest, String>

    /// The study-derived parameters forwarded to the Firebase chat function.
    private struct StudyDispatch {
        let functionName: String
        let studyID: String?
        let mayRetrieve: Bool
        /// Whether the study lets the model draw; the function refuses the tool otherwise.
        let generatesImages: Bool
        /// Whether the participant has written anything in the chat yet.
        let hasParticipantInput: Bool
        /// The chat the participant has open, for the function's safety check.
        let chat: ChatFunctionRequest.Chat?
    }

    /// A stream of the chat function: what it is given, and what the safety check owes the participant for it.
    private struct ChatStream {
        let request: ChatFunctionRequest
        /// Whether the request carries something the participant wrote, which always gets a verdict.
        let expectsParticipantVerdict: Bool
        let correlationID: String
    }

    private struct Error: LocalizedError, CustomDebugStringConvertible {
        let description: String

        var errorDescription: String? {
            String(localized: "Plainly could not load chat content. Please try again.")
        }

        var debugDescription: String {
            description
        }

        init(_ description: String) {
            self.description = description
        }
    }
    
    @ObservationIgnored @Dependency(FHIRInterpretationModule.self) private var interpretationModule
    @ObservationIgnored @MainActor @Dependency(ChatSafety.self) private var chatSafety

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable @concurrent (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let correlationID = AppDiagnostics.correlationID()
        let dispatch = await MainActor.run {
            let study = interpretationModule.currentStudy
            let hasParticipantInput = interpretationModule.hasParticipantInput
            return StudyDispatch(
                functionName: study?.study.chatFunctionName ?? Study.defaultChatFunctionName,
                studyID: study?.study.id,
                // Retrieval serves the participant's questions, so it starts with their first message: the
                // generated opening turn, and whatever tool calls it makes, have nothing to retrieve for.
                mayRetrieve: (study?.study.ragEnabled ?? false) && hasParticipantInput,
                generatesImages: study?.study.generatesImages ?? false,
                hasParticipantInput: hasParticipantInput,
                chat: chatSafety.chatId.map { .init(id: $0, messages: interpretationModule.recentMessages) }
            )
        }
        dispatchPrecondition(condition: .notOnQueue(.main))
        return try await interceptFirebaseRequest(
            body: body,
            operationID: operationID,
            dispatch: dispatch,
            correlationID: correlationID
        )
    }
}


extension FirebaseChatInterceptor {
    private func interceptFirebaseRequest(
        body: HTTPBody?,
        operationID: String,
        dispatch: StudyDispatch,
        correlationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let input = try await firebaseRequestBody(body, operationID: operationID, correlationID: correlationID)
        let requestMetadata: StudyChatResponsesRequestMetadata
        do {
            requestMetadata = try StudyChatResponsesRequestMetadata(body: input)
        } catch {
            throw Error("Invalid Responses API request")
        }
        // Only the participant's own chat retrieves: the resource summarizer shares this transport and
        // advertises no health-record tool, so it must never pull study documents into its prompt.
        let shouldUseRAG = dispatch.mayRetrieve && requestMetadata.isStudyChatRequest
        let queryItems = [
            "ragEnabled": shouldUseRAG ? "true" : "false",
            "generatesImages": dispatch.generatesImages && requestMetadata.isStudyChatRequest ? "true" : "false",
            "studyId": dispatch.studyID,
            "mockScenario": FeatureFlags.firebaseMockScenario?.rawValue
        ].compactMapValues { $0 }
        let request = ChatFunctionRequest(request: input, chat: requestMetadata.isStudyChatRequest ? dispatch.chat : nil)
        guard requestMetadata.usesStreaming else {
            let responseBody = try await callFirebaseFunction(
                name: dispatch.functionName,
                queryItems: queryItems,
                request: request,
                correlationID: correlationID
            )
            return (
                HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                HTTPBody(responseBody)
            )
        }
        let stream = streamFirebaseFunctionCall(
            name: dispatch.functionName,
            queryItems: queryItems,
            chatStream: ChatStream(
                request: request,
                expectsParticipantVerdict: requestMetadata.isStudyChatRequest
                    && requestMetadata.carriesUserMessage
                    && dispatch.hasParticipantInput,
                correlationID: correlationID
            )
        )
        let response = HTTPResponse(
            status: .ok,
            headerFields: [.contentType: "text/event-stream", .cacheControl: "no-cache", .connection: "keep-alive"]
        )
        return (response, HTTPBody(stream, length: .unknown))
    }

    private func firebaseRequestBody(
        _ body: HTTPBody?,
        operationID: String,
        correlationID: String
    ) async throws -> String {
        guard let body else {
            AppDiagnostics.network.fault("""
                Firebase inference request body is missing; correlation=\(correlationID, privacy: .public); \
                operation=\(operationID, privacy: .public)
                """)
            throw Error("Missing Body")
        }
        let data: ArraySlice<UInt8>
        do {
            data = try await body.data(upTo: 7 * 1024 * 1024)
        } catch {
            AppDiagnostics.network.logError(error, context: "Reading Firebase inference request body", correlationID: correlationID)
            throw error
        }
        guard let input = String(bytes: data, encoding: .utf8) else {
            AppDiagnostics.network.fault("""
                Firebase inference request body is not UTF-8; correlation=\(correlationID, privacy: .public); \
                operation=\(operationID, privacy: .public); bodyBytes=\(data.count)
                """)
            throw Error("Invalid Body Encoding")
        }
        return input
    }

    private func streamFirebaseFunctionCall(
        name: String,
        queryItems: [String: String],
        chatStream: ChatStream
    ) -> AsyncThrowingStream<HTTPBody.ByteChunk, any Swift.Error> {
        let callableName = firebaseCallableName(name: name, queryItems: queryItems)
        let callable = Functions.functions()
            .httpsCallable(
                callableName,
                requestAs: ChatFunctionRequest.self,
                responseAs: StreamResponse<String?, String?>.self
            )
        return AsyncThrowingStream(HTTPBody.ByteChunk.self) { continuation in
            // Not cancelled with the answer's reader: it also goes away when the answer fails, and the verdict on what
            // the participant wrote is needed most then. `forwardFirebaseStream` stops as soon as nothing is left to wait for.
            Task {
                await runFirebaseStream(callable, chatStream: chatStream, continuation: continuation)
            }
        }
    }

    private func callFirebaseFunction(
        name: String,
        queryItems: [String: String],
        request: ChatFunctionRequest,
        correlationID: String
    ) async throws -> String {
        let callable: FirebaseResponseCallable = Functions.functions()
            .httpsCallable(
                firebaseCallableName(name: name, queryItems: queryItems),
                requestAs: ChatFunctionRequest.self,
                responseAs: String.self
            )
        do {
            return try await callable.call(request)
        } catch {
            AppDiagnostics.network.logError(error, context: "Firebase callable response", correlationID: correlationID)
            throw error
        }
    }

    private func runFirebaseStream(
        _ callable: FirebaseChatCallable,
        chatStream: ChatStream,
        continuation: AsyncThrowingStream<HTTPBody.ByteChunk, any Swift.Error>.Continuation
    ) async {
        var awaitsParticipantVerdict = chatStream.expectsParticipantVerdict
        do {
            let stream = try callable.stream(chatStream.request)
            try await forwardFirebaseStream(
                stream,
                chatStream: chatStream,
                continuation: continuation,
                awaitsParticipantVerdict: &awaitsParticipantVerdict
            )
            continuation.finish()
        } catch {
            AppDiagnostics.network.logError(error, context: "Firebase callable stream", correlationID: chatStream.correlationID)
            continuation.finish(throwing: error)
        }
        if awaitsParticipantVerdict {
            // The request or its connection failed, so nobody knows whether the participant needs help.
            AppDiagnostics.chat.error("No safety verdict for a message; correlation=\(chatStream.correlationID, privacy: .public)")
            await apply(ChatSafetyVerdict(source: .participant, result: .unchecked), to: chatStream)
        }
    }

    private func apply(_ verdict: ChatSafetyVerdict, to chatStream: ChatStream) async {
        // The opening input is the app's own, whatever the check makes of it.
        guard let chatId = chatStream.request.chat?.id, verdict.source == .assistant || chatStream.expectsParticipantVerdict else {
            return
        }
        await chatSafety.apply(verdict, toChat: chatId)
    }

    private func firebaseCallableName(name: String, queryItems: [String: String]) -> String {
        var components =
            URLComponents(string: name, encodingInvalidCharacters: false) ?? URLComponents()
        let nameItems = components.queryItems ?? []
        let nameKeys = Set(nameItems.map(\.name))
        let additionalItems =
            queryItems
            .filter { !nameKeys.contains($0.key) }
            .sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        components.queryItems = nameItems + additionalItems
        let queryString = components.percentEncodedQuery ?? ""
        return if queryString.isEmpty {
            name
        } else {
            "\(components.percentEncodedPath)?\(queryString)"
        }
    }

    /// Passes the answer on and the verdicts to ``ChatSafety``, until the function is done or nobody needs the rest.
    private func forwardFirebaseStream<Stream: AsyncSequence>(
        _ stream: Stream,
        chatStream: ChatStream,
        continuation: AsyncThrowingStream<HTTPBody.ByteChunk, any Swift.Error>.Continuation,
        awaitsParticipantVerdict: inout Bool
    ) async throws where Stream.Element == StreamResponse<String?, String?> {
        var forwardedChunkCount = 0
        var forwardedByteCount = 0
        for try await event in stream {
            let chunk = try responseChunk(from: event)
            if case .result = event {
                return
            }
            switch chunk.map(ChatStreamChunk.init) {
            case .answer(let chunk):
                forwardedChunkCount += 1
                forwardedByteCount += chunk.utf8.count
                // An answer nobody reads any more is only worth following for the verdict that is still to come.
                if case .terminated = continuation.yield(HTTPBody.ByteChunk(chunk.utf8)), !awaitsParticipantVerdict {
                    return
                }
            case .answerFinished:
                continuation.finish()
            case .verdict(let verdict):
                if verdict.source == .participant {
                    awaitsParticipantVerdict = false
                }
                await apply(verdict, to: chatStream)
            case .unknown:
                AppDiagnostics.network.notice("Skipping an unknown chat event; correlation=\(chatStream.correlationID, privacy: .public)")
            case nil:
                continue
            }
        }
        AppDiagnostics.network.fault("""
            Firebase stream ended without a terminal result; correlation=\(chatStream.correlationID, privacy: .public); \
            forwardedChunks=\(forwardedChunkCount); forwardedBytes=\(forwardedByteCount)
            """)
        throw Error("Firebase chat function ended without a terminal result")
    }

    private func responseChunk(from event: StreamResponse<String?, String?>) throws -> String? {
        switch event {
        case .message(let chunk):
            return chunk
        case .result(nil):
            return nil
        case .result(.some):
            throw Error("Firebase chat function returned an unexpected nonempty result")
        }
    }
}


extension HTTPBody {
    fileprivate func data(upTo maxSize: Int) async throws -> ArraySlice<UInt8> {
        try await ArraySlice(collecting: self, upTo: maxSize)
    }
}
