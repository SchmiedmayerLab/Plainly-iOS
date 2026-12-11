//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import FirebaseStorage
import Foundation
import Grove
import PlainlyShared


@MainActor
final class FirebaseUpload: Module, EnvironmentAccessible, Sendable {
    @Dependency(ParticipantAccount.self) private var participantAccount

    func uploadReport(at url: URL, for study: Study) async throws {
        let correlationID = AppDiagnostics.correlationID()
        // A report retained from an earlier launch is retried during configuration, which would
        // otherwise run before the anonymous sign-in that the upload depends on.
        let userId: String
        do {
            userId = try await participantAccount.userId()
        } catch {
            AppDiagnostics.report.fault("""
                Report upload cannot start because Firebase has no authenticated user; \
                correlation=\(correlationID, privacy: .public); study=\(study.id, privacy: .public)
                """)
            throw error
        }
        guard !FeatureFlags.useFirebaseMockUploadError else {
            throw NSError(domain: "edu.stanford.plainly", code: 0, userInfo: [
                NSLocalizedDescriptionKey: "Simulated report upload failure"
            ])
        }
        let storagePath = try await StudyReportUpload.storagePath(studyID: study.id, reportAt: url)
        let storageRef = Storage.storage().reference(withPath: storagePath)
        let metadata = StorageMetadata()
        metadata.contentType = "application/octet-stream"
        metadata.customMetadata = ["userId": userId]
        do {
            _ = try await storageRef.putFileAsync(from: url, metadata: metadata)
        } catch {
            AppDiagnostics.report.logError(error, context: "Report upload", correlationID: correlationID)
            throw error
        }
    }
}
