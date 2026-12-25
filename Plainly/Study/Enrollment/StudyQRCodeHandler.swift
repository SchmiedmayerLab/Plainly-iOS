//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import PlainlyShared
import PlainlyStudyDefinitions


enum StudyQRCodeHandler {
    enum StudyActivationError: Error {
        case failedParsingQRCodePayload(any Error)
        case expiredTimestamp
        /// Unable to find a study for the specified id
        case unknownStudy
        /// The code is for another study than the one every launch is for.
        case otherStudy
        /// The study runs over weeks, and the code holds no enrollment code to it.
        case missingEnrollmentCode
        /// The code holds an enrollment code, and this launch has no server to check it with.
        case enrollmentUnavailable

        /// What the scanner tells the participant, who can act on none of it but should know which it is.
        var reason: LocalizedStringResource {
            switch self {
            case .failedParsingQRCodePayload:
                "This is not a Plainly enrollment code."
            case .expiredTimestamp:
                "This enrollment code has expired. Ask for a new one."
            case .unknownStudy:
                "This code belongs to a study this version of Plainly does not know."
            case .otherStudy:
                "This enrollment code belongs to a different study."
            case .missingEnrollmentCode:
                "This code is incomplete. Ask the study team for a new one."
            case .enrollmentUnavailable:
                "This study can only be joined while Plainly is connected to its server."
            }
        }
    }

    /// What a scanned QR code leads to.
    enum ScanResult: Hashable {
        /// A session of a single-session study, which starts right away.
        case session(study: Study, userInfo: [String: String])
        /// Joining the study with an enrollment code, as if the participant had typed it.
        case enrollment(study: Study, code: EnrollmentCode)
    }

    /// Reads a scanned QR code.
    ///
    /// - parameter payloadString: What the QR code holds.
    /// - parameter launchStudy: The study every launch is for, if there is one; a code for any other is rejected.
    /// - parameter canEnroll: Whether this launch can reach the server that checks enrollment codes.
    static func processQRCode(
        payload payloadString: String,
        launchStudy: Study?,
        canEnroll: Bool
    ) throws(StudyActivationError) -> ScanResult {
        let payload: StudyQRCodePayload
        do {
            payload = try StudyQRCodePayload(qrCodePayload: payloadString)
        } catch {
            throw .failedParsingQRCodePayload(error)
        }
        guard let study = Study.enrollable(withId: payload.studyId) else {
            throw .unknownStudy
        }
        if let launchStudy, launchStudy.id != study.id {
            throw .otherStudy
        }
        if let expirationTimestamp = payload.expires, expirationTimestamp < .now {
            throw .expiredTimestamp
        }
        // An enrollment code counts for a single-session study too: the server knows whether it is still good, and who
        // the session belongs to.
        if let code = payload.enrollmentCode {
            guard canEnroll else {
                throw .enrollmentUnavailable
            }
            return .enrollment(study: study, code: code)
        }
        guard !study.isLongitudinal else {
            throw .missingEnrollmentCode
        }
        return .session(study: study, userInfo: payload.userInfo)
    }
}


extension Study {
    /// The studies this build offers: the participant studies, and in development builds the ones for trying things out.
    static var enrollable: [Study] {
        Deployment.isDevelopment ? allStudies + previewStudies : allStudies
    }

    static func enrollable(withId id: Study.ID) -> Study? {
        enrollable.first { $0.id == id }
    }
}
