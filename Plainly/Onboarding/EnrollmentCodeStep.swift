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


/// Asks for the code the study team handed out, which decides how Plainly runs from here on.
///
/// A code for a longitudinal study leads on to that study's consent and enrolls the participant; a code for a
/// single-session study selects it, like scanning its QR code would. Sessions that start from a QR code skip
/// this step altogether.
struct EnrollmentCodeStep: View {
    @Environment(ManagedNavigationStack.Path.self) private var path
    @Environment(StudyEnrollment.self) private var studyEnrollment
    @Environment(FHIRInterpretationModule.self) private var interpretationModule

    @State private var input = ""
    @State private var viewState: ViewState = .idle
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
    }

    @ViewBuilder private var content: some View {
        if let enrollment = studyEnrollment.enrollment, let study = Study.enrollable(withId: enrollment.studyId) {
            // A reinstall keeps the account, and with it the enrollment; there is nothing left to enter.
            Label {
                Text("ENROLLMENT_CODE_ALREADY_ENROLLED \(study.title)")
            } icon: {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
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
                        await submit()
                    }
                }
        }
    }

    @ViewBuilder private var footer: some View {
        if studyEnrollment.enrollment != nil {
            PageActions("ENROLLMENT_CODE_CONTINUE") {
                path.nextStep()
            }
        } else {
            PageActions(
                primaryTitle: "ENROLLMENT_CODE_CONTINUE",
                primaryViewState: $viewState,
                primaryAction: {
                    try await join()
                },
                secondaryTitle: "ENROLLMENT_CODE_SKIP",
                secondaryAction: {
                    path.nextStep()
                }
            )
            // Only joining needs a code; skipping stays open, since QR-based sessions have none to enter.
            .actionButtonDisabled(.primary, EnrollmentCode(input) == nil && viewState != .processing)
        }
    }

    private func submit() async {
        guard viewState != .processing, EnrollmentCode(input) != nil else {
            return
        }
        viewState = .processing
        do {
            try await join()
            viewState = .idle
        } catch {
            viewState = .error(AnyLocalizedError(error: error))
        }
    }

    private func join() async throws {
        guard let code = EnrollmentCode(input) else {
            throw StudyEnrollment.EnrollmentError.invalidCode
        }
        isFocused = false
        let lookup = try await studyEnrollment.lookUp(code)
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
}
