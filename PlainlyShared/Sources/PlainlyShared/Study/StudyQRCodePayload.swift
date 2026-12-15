//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

public import Foundation


/// What a study's QR code holds: the study it leads to, and what joining that study takes.
///
/// A QR code with an ``EnrollmentCode`` works like typing that code: the server checks it and knows which participant it
/// was made for. A longitudinal study needs one, while a single-session study can also start from its QR code alone.
///
/// Plainly-Firebase's `create-enrollment-codes` script creates QR codes with an enrollment code too, in this format.
///
/// Printed codes outlive the app versions that created them, so fields can be added but never renamed or removed.
public struct StudyQRCodePayload: Hashable, Sendable {
    public let studyId: Study.ID
    /// When the QR code stops working, or `nil` if it never does.
    public let expires: Date?
    /// What the study team wants recorded with the session, e.g. the participant's id under `pid`.
    public let userInfo: [String: String]
    /// The code the participant joins the study with, which a longitudinal study requires.
    public let enrollmentCode: EnrollmentCode?

    /// Creates the payload of a QR code that starts a session of a single-session study on its own.
    public init(studyId: Study.ID, expires: Date?, participantId: String) {
        self.studyId = studyId
        self.expires = expires
        self.userInfo = participantId.isEmpty ? [:] : ["pid": participantId]
        self.enrollmentCode = nil
    }

    /// Creates the payload of a QR code that holds an enrollment code, which works for as long as that code does.
    public init(studyId: Study.ID, enrollmentCode: EnrollmentCode) {
        self.studyId = studyId
        self.expires = nil
        self.userInfo = [:]
        self.enrollmentCode = enrollmentCode
    }

    /// Reads the payload of a scanned QR code.
    public init(qrCodePayload payload: String) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .roundedUnixTimestamp
        self = try decoder.decode(Self.self, from: Data(payload.utf8))
    }

    /// The payload in the form that goes into the QR code.
    public func qrCodePayload() throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .roundedUnixTimestamp
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }
}


extension StudyQRCodePayload: Codable {
    private enum CodingKeys: String, CodingKey {
        // using short keys to reduce the amount of data going into the QR code.
        case studyId = "s"
        case expires = "e"
        case userInfo = "i"
        case enrollmentCode = "c"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        studyId = try container.decode(String.self, forKey: .studyId)
        expires = try container.decodeIfPresent(Date.self, forKey: .expires)
        userInfo = try container.decodeIfPresent([String: String].self, forKey: .userInfo) ?? [:]
        enrollmentCode = try container.decodeIfPresent(EnrollmentCode.self, forKey: .enrollmentCode)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(studyId, forKey: .studyId)
        try container.encodeIfPresent(expires, forKey: .expires)
        try container.encodeIfPresent(userInfo.isEmpty ? nil : userInfo, forKey: .userInfo)
        try container.encodeIfPresent(enrollmentCode, forKey: .enrollmentCode)
    }
}


extension JSONEncoder.DateEncodingStrategy {
    /// A date encoding strategy that represents `Date` values as floored unix timestamps (i.e., rounded down to the next second).
    ///
    /// The motivation here is to be able to save on bytes when storing a `Date` in a QR code.
    /// This does result in a small loss in precision, but allows us to save ~41% of the bytes required to store the value.
    fileprivate static let roundedUnixTimestamp = Self.custom { date, encoder in
        let timestamp = Int(date.timeIntervalSince1970)
        var container = encoder.singleValueContainer()
        try container.encode(timestamp)
    }
}


extension JSONDecoder.DateDecodingStrategy {
    /// A date decoding strategy that represents `Date` values as floored unix timestamps (i.e., rounded down to the next second).
    ///
    /// The motivation here is to be able to save on bytes when storing a `Date` in a QR code.
    /// This does result in a small loss in precision, but allows us to save ~41% of the bytes required to store the value.
    fileprivate static let roundedUnixTimestamp = Self.custom { decoder in
        let container = try decoder.singleValueContainer()
        let timestamp = try container.decode(Int.self)
        return Date(timeIntervalSince1970: TimeInterval(timestamp))
    }
}
