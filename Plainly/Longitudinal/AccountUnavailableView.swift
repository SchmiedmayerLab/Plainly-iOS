//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import SwiftUI


/// Shown instead of anything else once the participant's anonymous account is gone from this device.
///
/// Plainly never creates a second account for a participant, since their data would no longer add up; the study team
/// can look the previous one up by the id shown here.
struct AccountUnavailableView: View {
    let previousUserId: String

    var body: some View {
        ContentUnavailableView {
            Label("ACCOUNT_UNAVAILABLE_TITLE", systemImage: "person.crop.circle.badge.exclamationmark")
        } description: {
            Text("ACCOUNT_UNAVAILABLE_DESCRIPTION")
        } actions: {
            Text(previousUserId)
                .font(.footnote.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .accessibilityLabel(Text("ACCOUNT_UNAVAILABLE_ID_LABEL \(previousUserId)"))
        }
    }
}
