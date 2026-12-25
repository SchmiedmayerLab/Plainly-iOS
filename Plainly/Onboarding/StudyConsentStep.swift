//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GroveConsent
import GroveViews
import PlainlyShared
import SwiftUI


/// The consent form of the longitudinal study an enrollment code resolved to.
///
/// Signing it uploads the form as a PDF to the participant's folder of the study, and only then enrolls them: the
/// server keeps no enrollment without the form it was given under.
struct StudyConsentStep: View {
    private enum ConsentError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            String(localized: "The consent form for this study could not be loaded. Please update Plainly.")
        }
    }

    let lookup: StudyEnrollment.CodeLookup

    @Environment(ManagedNavigationStack.Path.self) private var path
    @Environment(StudyEnrollment.self) private var studyEnrollment

    @State private var consentDocument: ConsentDocument?
    @State private var viewState: ViewState = .idle

    var body: some View {
        OnboardingConsentView(consentDocument: consentDocument, title: "\(lookup.study.title)", viewState: $viewState) {
            try await signAndEnroll()
        }
        .viewStateAlert(state: $viewState)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                // The participant keeps their own copy of what they signed.
                ConsentShareButton(consentDocument: consentDocument, viewState: $viewState)
            }
        }
        .task {
            loadConsentDocument()
        }
    }

    private func loadConsentDocument() {
        guard consentDocument == nil else {
            return
        }
        do {
            guard let name = lookup.study.longitudinal?.consentDocument,
                  let url = Bundle.main.url(forResource: name, withExtension: "md") else {
                throw ConsentError.unavailable
            }
            consentDocument = try ConsentDocument(contentsOf: url)
        } catch {
            AppDiagnostics.study.logError(error, context: "Loading the consent document")
            viewState = .error(AnyLocalizedError(error: ConsentError.unavailable))
        }
    }

    private func signAndEnroll() async throws {
        guard let consentDocument else {
            throw ConsentError.unavailable
        }
        let export = try consentDocument.export(using: .init())
        guard let pdf = export.pdf.dataRepresentation() else {
            throw StudyEnrollment.EnrollmentError.consentMissing
        }
        try await studyEnrollment.enroll(with: lookup, consentPDF: pdf)
        path.nextStep()
    }
}
