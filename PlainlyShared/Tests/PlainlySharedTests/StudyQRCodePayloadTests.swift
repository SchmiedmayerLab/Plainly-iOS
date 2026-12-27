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


/// Printed QR codes outlive the app version that created them, so what they hold is pinned here.
struct StudyQRCodePayloadTests {
    /// The payload's JSON, field by field.
    private struct Fields: Decodable, Equatable {
        struct UserInfo: Decodable, Equatable {
            let pid: String
        }

        let s: String // swiftlint:disable:this identifier_name
        var e: Int? // swiftlint:disable:this identifier_name
        var i: UserInfo? // swiftlint:disable:this identifier_name
        var c: String? // swiftlint:disable:this identifier_name
    }

    private static let studyId = "edu.stanford.plainly.example"

    private static func fields(of payload: StudyQRCodePayload) throws -> Fields {
        try JSONDecoder().decode(Fields.self, from: Data(payload.qrCodePayload().utf8))
    }

    @Test
    func readsASingleSessionCode() throws {
        let payload = try StudyQRCodePayload(qrCodePayload: #"{"s":"\#(Self.studyId)","e":1767225600,"i":{"pid":"P-7"}}"#)

        #expect(payload.studyId == Self.studyId)
        #expect(payload.expires == Date(timeIntervalSince1970: 1_767_225_600))
        #expect(payload.userInfo == ["pid": "P-7"])
        #expect(payload.enrollmentCode == nil)
    }

    /// The form that Plainly-Firebase's `create-enrollment-codes` script writes, whose tests pin it too.
    @Test
    func readsAnEnrollmentCode() throws {
        let payload = try StudyQRCodePayload(qrCodePayload: #"{"s":"\#(Self.studyId)","c":"abcd-1234"}"#)

        #expect(payload == StudyQRCodePayload(studyId: Self.studyId, enrollmentCode: try #require(EnrollmentCode("ABCD1234"))))
        #expect(payload.expires == nil)
    }

    @Test
    func writesOnlyWhatACodeNeeds() throws {
        let session = StudyQRCodePayload(studyId: Self.studyId, expires: nil, participantId: "")
        let expiring = StudyQRCodePayload(studyId: Self.studyId, expires: Date(timeIntervalSince1970: 1_767_225_600.9), participantId: "P-7")
        let enrollment = StudyQRCodePayload(studyId: Self.studyId, enrollmentCode: try #require(EnrollmentCode("abcd-1234")))

        #expect(try session.qrCodePayload() == #"{"s":"\#(Self.studyId)"}"#)
        #expect(try Self.fields(of: expiring) == Fields(s: Self.studyId, e: 1_767_225_600, i: .init(pid: "P-7")))
        #expect(try Self.fields(of: enrollment) == Fields(s: Self.studyId, c: "ABCD1234"))
    }

    @Test(arguments: [
        "ABCD1234",
        "https://example.com",
        #"{"c":"ABCD1234"}"#,
        #"{"s":"edu.stanford.plainly.example","c":"not a code!"}"#
    ])
    func rejectsWhatIsNotAStudyCode(payload: String) {
        #expect(throws: (any Error).self) {
            try StudyQRCodePayload(qrCodePayload: payload)
        }
    }
}
