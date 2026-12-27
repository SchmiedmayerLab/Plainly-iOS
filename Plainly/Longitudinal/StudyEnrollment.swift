//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import FirebaseFirestore
import FirebaseFunctions
import FirebaseStorage
import Foundation
import Grove
import GroveFoundation
import Observation
import PlainlyShared
import PlainlyStudyDefinitions


/// A participant's enrollment in a longitudinal study, as the server recorded it.
struct Enrollment: Hashable, Sendable {
    let studyId: Study.ID
    /// The label the study team gave the participant's code, if any.
    let participantId: String?
    let enrolledAt: Date
}


/// Resolves enrollment codes and keeps track of the longitudinal study the participant is enrolled in.
///
/// The enrollment lives on the server, in the participant's `users/{uid}` document, which only the
/// `enrollInStudy` function writes. The app follows that document, so a reinstall that keeps the participant's
/// account finds their study again without asking for anything.
@MainActor
@Observable
final class StudyEnrollment: Module, EnvironmentAccessible, Sendable {
    enum State: Equatable {
        /// The participant's account or its enrollment record have not been read yet.
        case loading
        case notEnrolled
        case enrolled(Enrollment)
    }

    /// What an enrollment code stands for, before the participant has joined anything.
    struct CodeLookup: Hashable {
        let code: EnrollmentCode
        let study: Study
        let participantId: String?
        /// Whether this account already joined with this code, e.g. before the app was reinstalled.
        let alreadyEnrolled: Bool
    }

    enum EnrollmentError: LocalizedError {
        case invalidCode
        case expiredCode
        case usedCode
        case unknownStudy
        case enrolledElsewhere
        /// The code is for another study than the one every launch is for.
        case otherStudy
        case consentMissing
        case unreachable

        var errorDescription: String? {
            switch self {
            case .invalidCode:
                String(localized: "This enrollment code is not valid. Check it and try again.")
            case .expiredCode:
                String(localized: "This enrollment code has expired. Please ask the study team for a new one.")
            case .usedCode:
                String(localized: "This enrollment code has already been used.")
            case .unknownStudy:
                String(localized: "This code belongs to a study this version of Plainly does not know. Please update the app.")
            case .enrolledElsewhere:
                String(localized: "You are already enrolled in another study.")
            case .otherStudy:
                String(localized: "This enrollment code belongs to a different study.")
            case .consentMissing:
                String(localized: "Your signed consent form could not be saved. Please try again.")
            case .unreachable:
                String(localized: "Plainly could not reach the study server. Check your internet connection and try again.")
            }
        }
    }

    enum FinalizationError: LocalizedError {
        case unsentAnswers

        var errorDescription: String? {
            String(localized: "Some of your answers have not reached the study yet. Connect to the internet and try again.")
        }
    }

    @ObservationIgnored @Dependency(ParticipantAccount.self) private var participantAccount
    @ObservationIgnored @Dependency(Participation.self) private var participation
    // periphery:ignore - declared so Firestore's settings are applied before the enrollment record is read
    @ObservationIgnored @Dependency(FirestoreConfiguration.self) private var firestoreConfiguration

    private(set) var state: State = .loading {
        didSet {
            switch state {
            case .enrolled(let enrollment):
                LocalPreferencesStore.standard[.enrolledStudyId] = enrollment.studyId
                // Also after a reinstall, which finds the enrollment again: the account must outlive every launch.
                participation.enrolledInLongitudinalStudy()
            case .notEnrolled:
                LocalPreferencesStore.standard[.enrolledStudyId] = nil
            case .loading:
                break
            }
        }
    }

    var enrollment: Enrollment? {
        if case .enrolled(let enrollment) = state {
            enrollment
        } else {
            nil
        }
    }

    @ObservationIgnored private var listener: (any ListenerRegistration)?
    @ObservationIgnored private var finalization: Task<Void, any Error>?

    func configure() {
        Task {
            await followEnrollmentRecord()
        }
    }

    /// Ends the participant's time in their longitudinal study on this device: at the end of its wrap-up, or earlier
    /// when they finalize their participation.
    ///
    /// Forgets the enrollment and signs the participant's account out, so the app starts over at the onboarding. The
    /// study keeps everything they contributed under that account, which is why nothing happens until the server
    /// confirmed every chat message and survey answer: Firestore keeps writes made offline per account, and nothing
    /// would send them once the participant is signed out.
    ///
    /// Only one finalization runs at a time: a second request, such as the wrap-up ending while the participant
    /// finalizes, shares the one underway, and one after the enrollment is gone does nothing.
    ///
    /// - parameter leave: Forgets what else belongs to the study, right before the enrollment goes.
    /// - Throws: ``FinalizationError/unsentAnswers`` if the server did not confirm the participant's answers in time.
    func finalizeParticipation(leaving leave: @escaping @MainActor () -> Void) async throws {
        if let finalization {
            try await finalization.value
            return
        }
        guard enrollment != nil else {
            return
        }
        let finalization = Task {
            try await performFinalization(leaving: leave)
        }
        self.finalization = finalization
        defer {
            self.finalization = nil
        }
        try await finalization.value
    }

    private func performFinalization(leaving leave: @MainActor () -> Void) async throws {
        try await waitForPendingWrites(atMost: .seconds(10))
        leave()
        // Marked first: a launch cut short from here on still signs the account out.
        participation.finishedLongitudinalStudy()
        listener?.remove()
        listener = nil
        state = .notEnrolled
        LocalPreferencesStore.standard[.onboardingFlowComplete] = false
        await participantAccount.replaceEndedAccount()
    }

    private func waitForPendingWrites(atMost timeout: Duration) async throws {
        let outcome = WriteOutcome()
        // Left running past the timeout: Firestore offers no way to stop waiting, and it ends once the writes reach the server.
        Task { @MainActor in
            do {
                try await Firestore.firestore().waitForPendingWrites()
                outcome.complete(with: nil)
            } catch {
                outcome.complete(with: error)
            }
        }
        Task { @MainActor in
            try? await Task.sleep(for: timeout)
            outcome.complete(with: FinalizationError.unsentAnswers)
        }
        try await outcome.value
    }

    /// Looks up what `code` stands for without joining anything, so the app knows which mode it unlocks.
    func lookUp(_ code: EnrollmentCode) async throws -> CodeLookup {
        _ = try await participantAccount.userId()
        await followEnrollmentRecord()
        let callable = Functions.functions().httpsCallable(
            "lookupEnrollmentCode",
            requestAs: LookupRequest.self,
            responseAs: LookupResponse.self
        )
        let response: LookupResponse
        do {
            response = try await callable.call(LookupRequest(code: code.normalized))
        } catch {
            throw Self.enrollmentError(for: error, context: "Looking up an enrollment code")
        }
        guard let study = Study.enrollable(withId: response.studyId) else {
            AppDiagnostics.study.error("Enrollment code resolves to the unknown study '\(response.studyId, privacy: .public)'")
            throw EnrollmentError.unknownStudy
        }
        return CodeLookup(
            code: code,
            study: study,
            participantId: response.participantId,
            alreadyEnrolled: response.alreadyEnrolled
        )
    }

    /// Joins the longitudinal study `lookup` resolved to, recording the signed consent form with the enrollment.
    ///
    /// The consent form is uploaded first, because the server only enrolls a participant whose form it holds.
    /// Joining a study the account is already enrolled in changes nothing, so a failed attempt can simply be repeated.
    ///
    /// - parameter consentPDF: The signed consent form, or `nil` for a study whose consent is collected elsewhere.
    func enroll(with lookup: CodeLookup, consentPDF: Data?) async throws {
        let userId = try await participantAccount.userId()
        let correlationID = AppDiagnostics.correlationID()
        var consentFile: String?
        if let consentPDF {
            let path = Self.consentPath(studyId: lookup.study.id, userId: userId)
            let metadata = StorageMetadata()
            metadata.contentType = "application/pdf"
            do {
                _ = try await Storage.storage().reference(withPath: path).putDataAsync(consentPDF, metadata: metadata)
            } catch {
                AppDiagnostics.study.logError(error, context: "Uploading the signed consent form", correlationID: correlationID)
                throw EnrollmentError.consentMissing
            }
            consentFile = path
        }
        let callable = Functions.functions().httpsCallable(
            "enrollInStudy",
            requestAs: EnrollRequest.self,
            responseAs: EnrollResponse.self
        )
        let response: EnrollResponse
        do {
            response = try await callable.call(EnrollRequest(code: lookup.code.normalized, consentFile: consentFile))
        } catch {
            throw Self.enrollmentError(for: error, context: "Enrolling in a study")
        }
        // The record follows through the listener as well; setting it here moves on without waiting for it.
        state = .enrolled(Enrollment(
            studyId: response.studyId,
            participantId: response.participantId,
            enrolledAt: Date(timeIntervalSince1970: response.enrolledAtMillis / 1000)
        ))
        await followEnrollmentRecord()
    }

    /// Starts following the participant's enrollment record, once their account is signed in.
    ///
    /// A device that could not sign in at launch shows the session mode, as a study it never joined would.
    private func followEnrollmentRecord() async {
        guard listener == nil else {
            return
        }
        let userId: String
        do {
            userId = try await participantAccount.userId()
        } catch {
            if state == .loading {
                state = .notEnrolled
            }
            return
        }
        guard listener == nil else {
            return
        }
        listener = Firestore.firestore().collection("users").document(userId).addSnapshotListener { [weak self] snapshot, error in
            MainActor.assumeIsolated {
                guard let self else {
                    return
                }
                if let error {
                    AppDiagnostics.study.logError(error, context: "Following the enrollment record")
                    if self.state == .loading {
                        self.state = .notEnrolled
                    }
                    return
                }
                self.apply(snapshot?.data() ?? [:])
            }
        }
    }

    private func apply(_ data: [String: Any]) {
        guard let record = data["enrollment"] as? [String: Any],
              let studyId = record["studyId"] as? String,
              let enrolledAt = (record["enrolledAt"] as? Timestamp)?.dateValue() else {
            // A record that has not synced yet must not take back an enrollment that was just confirmed.
            if enrollment == nil {
                state = .notEnrolled
            }
            return
        }
        state = .enrolled(Enrollment(studyId: studyId, participantId: record["participantId"] as? String, enrolledAt: enrolledAt))
    }
}


extension StudyEnrollment {
    private struct LookupRequest: Encodable {
        // periphery:ignore - read by the encoder that sends the request, which Periphery does not follow
        let code: String
    }

    private struct LookupResponse: Decodable {
        let studyId: String
        let participantId: String?
        let alreadyEnrolled: Bool
    }

    private struct EnrollRequest: Encodable {
        // periphery:ignore - read by the encoder that sends the request, which Periphery does not follow
        let code: String
        // periphery:ignore - read by the encoder that sends the request, which Periphery does not follow
        let consentFile: String?
    }

    private struct EnrollResponse: Decodable {
        let studyId: String
        let participantId: String?
        let enrolledAtMillis: Double
    }

    /// Where a participant's signed consent form goes; each signature gets its own file.
    static func consentPath(studyId: Study.ID, userId: String, signedAt date: Date = .now) -> String {
        let timestamp = date.formatted(.iso8601).replacingOccurrences(of: ":", with: "-")
        return "studies/\(studyId)/consents/\(userId)/consent-\(timestamp).pdf"
    }

    private static func enrollmentError(for error: any Error, context: String) -> any Error {
        AppDiagnostics.study.logError(error, context: context)
        let nsError = error as NSError
        guard nsError.domain == FunctionsErrorDomain, let code = FunctionsErrorCode(rawValue: nsError.code) else {
            return error
        }
        return switch code {
        case .invalidArgument, .notFound:
            EnrollmentError.invalidCode
        case .failedPrecondition:
            // The server uses it for an expired code, a missing consent form, and another study's enrollment alike.
            if nsError.localizedDescription.localizedCaseInsensitiveContains("expired") {
                EnrollmentError.expiredCode
            } else if nsError.localizedDescription.localizedCaseInsensitiveContains("consent") {
                EnrollmentError.consentMissing
            } else {
                EnrollmentError.enrolledElsewhere
            }
        case .resourceExhausted:
            EnrollmentError.usedCode
        case .unavailable, .deadlineExceeded, .internal, .unknown, .unauthenticated:
            EnrollmentError.unreachable
        default:
            error
        }
    }
}
