//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2025 Stanford University
//
// SPDX-License-Identifier: MIT
//

import Foundation
import GroveFoundation
import PlainlyShared
import PlainlyStudyDefinitions
import SwiftUI


struct CreateEnrollmentQRCodeSheet: View {
    private struct CodeGenerationOptions: Equatable {
        var studyId: Study.ID?
        var expires = true
        var validDuration: Duration = .seconds(5)
        var correctionLevel: QRCodeGenerator.CorrectionLevel = .high
        var participantId: String = ""
        /// The code a longitudinal study's QR code enrolls participants with.
        var enrollmentCode: String = ""

        var study: Study? {
            studyId.flatMap(Study.enrollable(withId:))
        }

        /// Whether the QR code is made anew every few seconds, which only a session's is.
        var refreshes: Bool {
            expires && study?.isLongitudinal == false
        }
    }
    
    @State private var options = CodeGenerationOptions()
    @State private var qrCode: Image?
    @State private var imageRefreshTask: Task<Void, any Error>?
    
    var body: some View {
        NavigationStack {
            HStack {
                GeometryReader { geometry in
                    HStack(spacing: 0) {
                        leftColumn
                            .frame(width: geometry.size.width * 0.67)
                        Divider()
                        rightColumn
                    }
                }
            }
            .navigationTitle("Create Study Enrollment QR Code")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onChange(of: options) { _, options in
            updateQRCode()
            imageRefreshTask?.cancel()
            imageRefreshTask = Task {
                guard options.refreshes else {
                    return
                }
                while true {
                    try? await Task.sleep(for: options.validDuration / 2)
                    guard !Task.isCancelled else {
                        return
                    }
                    updateQRCode()
                }
            }
        }
    }
    
    @ViewBuilder private var leftColumn: some View {
        VStack {
            if let qrCode {
                qrCode
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 600, height: 600)
            } else if options.study?.isLongitudinal == true {
                Text("Enter an enrollment code on the right.")
            } else {
                Text("Select a study on the right.")
            }
        }
    }
    
    @ViewBuilder private var rightColumn: some View {
        Form {
            Section {
                Picker("Study", selection: $options.studyId) {
                    Text("–")
                        .tag(Study.ID?.none)
                        .selectionDisabled()
                    Divider()
                    ForEach(Study.enrollable) { study in
                        Text(study.title)
                            .tag(study.id)
                    }
                }
            }
            if options.study?.isLongitudinal == true {
                enrollmentCodeSection
            } else {
                expirationSection
            }
            Section("Other") {
                Picker("Correction Level", selection: $options.correctionLevel) {
                    Text("Low")
                        .tag(QRCodeGenerator.CorrectionLevel.low)
                    Text("Medium")
                        .tag(QRCodeGenerator.CorrectionLevel.medium)
                    Text("High")
                        .tag(QRCodeGenerator.CorrectionLevel.high)
                    Text("Highest")
                        .tag(QRCodeGenerator.CorrectionLevel.highest)
                }
            }
            // The server knows which participant an enrollment code was made for.
            if options.study?.isLongitudinal != true {
                additionalFieldsSection
            }
        }
    }

    private var additionalFieldsSection: some View {
        Section("Additional Fields") {
            HStack {
                Text("Participant ID")
                Spacer()
                TextField("", text: $options.participantId)
                    .monospaced()
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    private var enrollmentCodeSection: some View {
        Section {
            TextField("Enrollment Code", text: $options.enrollmentCode)
                .monospaced()
                .autocorrectionDisabled()
        } footer: {
            Text("STUDY_QR_CODE_GEN_ENROLLMENT_CODE_FOOTER")
        }
    }

    private var expirationSection: some View {
        Section {
            Toggle("Expires", isOn: $options.expires)
            if options.expires {
                Picker("Valid for", selection: $options.validDuration) {
                    let options: [Duration] = [.seconds(5), .seconds(30)]
                    ForEach(options, id: \.self) { option in
                        Text(option, format: Duration.UnitsFormatStyle(allowedUnits: [.hours, .minutes, .seconds], width: .narrow))
                            .tag(option)
                    }
                }
            }
        } footer: {
            Text("STUDY_QR_CODE_GEN_EXPIRATION_FOOTER")
        }
    }
    
    /// What the QR code holds, once the options say enough.
    private var payload: StudyQRCodePayload? {
        guard let study = options.study else {
            return nil
        }
        if study.isLongitudinal {
            return EnrollmentCode(options.enrollmentCode).map { StudyQRCodePayload(studyId: study.id, enrollmentCode: $0) }
        }
        return StudyQRCodePayload(
            studyId: study.id,
            expires: options.expires ? .now + options.validDuration.timeInterval : nil,
            participantId: options.participantId
        )
    }

    private func updateQRCode() {
        guard let payload = try? payload?.qrCodePayload() else {
            qrCode = nil
            return
        }
        qrCode = QRCodeGenerator.qrCode(withPayload: payload, correctionLevel: options.correctionLevel)
    }
}
