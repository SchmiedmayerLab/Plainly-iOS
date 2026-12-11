//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import PlainlyStudyDefinitions
import Testing


struct LongitudinalStudyDefinitionTests {
    @Test
    func demoStudyIsLongitudinalAndOnlyAPreview() {
        #expect(Study.longitudinalDemo.isLongitudinal)
        #expect(Study.previewStudies.contains(Study.longitudinalDemo))
        #expect(Study.allStudies.allSatisfy { !$0.isLongitudinal })
    }

    @Test
    func previewsKeepTheLongitudinalConfiguration() {
        #expect(Study.longitudinalDemo.enablingPreviews().longitudinal == Study.longitudinalDemo.longitudinal)
    }
}
