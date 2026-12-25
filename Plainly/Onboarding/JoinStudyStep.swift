//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveViews
import PlainlyShared
import SwiftUI


/// The onboarding's last step, where the participant joins a study, and which they come back to whenever they are in
/// none.
///
/// They type an enrollment code or scan their study's QR code, and the study decides what follows: a longitudinal study
/// leads on to its consent and enrolls the participant, and a single-session study starts a session, which lasts until
/// the app is terminated (see ``Participation``).
struct JoinStudyStep: View {
    @Environment(ManagedNavigationStack.Path.self) private var path
    @Environment(StudyEnrollment.self) private var studyEnrollment: StudyEnrollment?
    @Environment(FHIRInterpretationModule.self) private var interpretationModule

    @State private var input = ""
    @State private var viewState: ViewState = .idle
    @State private var isPresentingQRCodeScanner = false
    /// What a scanned QR code leads to, which begins once the scanner is gone.
    @State private var scanResult: StudyQRCodeHandler.ScanResult?
    @FocusState private var isFocused: Bool

    var body: some View {
        PageView {
            PageHeader(
                title: "ENROLLMENT_CODE_TITLE",
                subtitle: "ENROLLMENT_CODE_SUBTITLE",
                image: Image(systemName: "person.badge.key.fill") // swiftlint:disable:this accessibility_label_for_image
            )
        } content: {
            content
        } footer: {
            footer
        }
        .viewStateAlert(state: $viewState)
        .navigationBarBackButtonHidden(viewState == .processing)
        .qrCodeScanningSheet(
            isPresented: $isPresentingQRCodeScanner,
            onDismiss: followScannedCode,
            onSuccess: accept(qrCode:)
        )
    }

    @ViewBuilder private var content: some View {
        if let enrollment = studyEnrollment?.enrollment, let study = Study.enrollable(withId: enrollment.studyId) {
            // A reinstall keeps the account, and with it the enrollment; there is nothing left to enter.
            Label {
                Text("ENROLLMENT_CODE_ALREADY_ENROLLED \(study.title)")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else if studyEnrollment != nil {
            TextField("ENROLLMENT_CODE_PLACEHOLDER", text: $input)
                .font(.title2.monospaced())
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)
                .submitLabel(.continue)
                .focused($isFocused)
                .padding()
                .background(.fill.tertiary, in: .rect(cornerRadius: 12))
                .disabled(viewState == .processing)
                .accessibilityIdentifier("EnrollmentCodeField")
                .onSubmit {
                    Task {
                        await submit(EnrollmentCode(input), for: Plainly.launchLongitudinalStudy)
                    }
                }
        }
    }

    @ViewBuilder private var footer: some View {
        if studyEnrollment?.enrollment != nil {
            PageActions("ENROLLMENT_CODE_CONTINUE") {
                path.nextStep()
            }
        } else if studyEnrollment == nil {
            // Without Firebase, which checks codes, a QR code is the only way into a study.
            PageActions("ENROLLMENT_CODE_SCAN_QR_CODE") {
                isPresentingQRCodeScanner = true
            }
        } else {
            PageActions(
                primaryTitle: "ENROLLMENT_CODE_CONTINUE",
                primaryViewState: $viewState,
                primaryAction: {
                    try await join(with: EnrollmentCode(input), to: Plainly.launchLongitudinalStudy)
                },
                secondaryTitle: "ENROLLMENT_CODE_SCAN_QR_CODE",
                secondaryAction: {
                    isPresentingQRCodeScanner = true
                }
            )
            // Only continuing needs a typed code; a QR code carries its own.
            .actionButtonDisabled(.primary, EnrollmentCode(input) == nil && viewState != .processing)
        }
    }

    /// Joins with a code that does not come from the Continue button, which keeps track of its own state.
    private func submit(_ code: EnrollmentCode?, for study: Study?) async {
        guard viewState != .processing, let code else {
            return
        }
        viewState = .processing
        do {
            try await join(with: code, to: study)
            viewState = .idle
        } catch {
            viewState = .error(AnyLocalizedError(error: error))
        }
    }

    /// Joins the study `code` is for.
    ///
    /// - parameter study: The only study the code may be for: the one a QR code names, or the one every launch is for.
    private func join(with code: EnrollmentCode?, to study: Study?) async throws {
        guard let studyEnrollment, let code else {
            throw StudyEnrollment.EnrollmentError.invalidCode
        }
        isFocused = false
        let lookup = try await studyEnrollment.lookUp(code)
        if let study, lookup.study.id != study.id {
            throw StudyEnrollment.EnrollmentError.otherStudy
        }
        guard let longitudinal = lookup.study.longitudinal else {
            interpretationModule.currentStudy = .starting(
                lookup.study,
                userInfo: InProgressStudy.userInfo(participantId: lookup.participantId)
            )
            path.nextStep()
            return
        }
        if lookup.alreadyEnrolled || longitudinal.consentDocument == nil {
            try await studyEnrollment.enroll(with: lookup, consentPDF: nil)
            path.nextStep()
        } else {
            path.append(customView: StudyConsentStep(lookup: lookup))
        }
    }

    private func accept(qrCode payload: String) -> QRCodeScanningResponse {
        guard scanResult == nil else {
            return .stopScanning
        }
        do {
            scanResult = try StudyQRCodeHandler.processQRCode(
                payload: payload,
                launchStudy: Plainly.launchLongitudinalStudy,
                canEnroll: studyEnrollment != nil
            )
            isPresentingQRCodeScanner = false
            return .stopScanning
        } catch {
            AppDiagnostics.study.logError(error, context: "Selecting study from QR code")
            return .rejected(reason: error.reason)
        }
    }

    /// Follows the QR code that was scanned, once its scanner is gone: starting a session closes the onboarding, and
    /// enrolling leads to the next page, neither of which must overlap with the scanner closing.
    private func followScannedCode() {
        guard let scanResult else {
            return
        }
        self.scanResult = nil
        switch scanResult {
        case let .session(study, userInfo):
            interpretationModule.currentStudy = .starting(study, userInfo: userInfo)
            path.nextStep()
        case let .enrollment(study, code):
            Task {
                await submit(code, for: study)
            }
        }
    }
}
