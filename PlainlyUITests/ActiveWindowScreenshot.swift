//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import XCTest


extension XCUIElement {
    /// Captures the display containing this app window, including system UI such as the keyboard.
    @MainActor
    func activeDisplayScreenshot() -> XCUIScreenshot {
        let size = frame.size
        // XCTest may round a Duo framebuffer down by a fraction of a point.
        let screens = XCUIScreen.screens.lazy.map { $0.screenshot() }
        return screens.first { capture in
            let image = capture.image.size
            return abs(max(image.width, image.height) - max(size.width, size.height)) < 1
                && abs(min(image.width, image.height) - min(size.width, size.height)) < 1
        } ?? screenshot()
    }
}


extension XCTestCase {
    @MainActor
    func attachScreen(for window: XCUIElement, named name: String) {
        let attachment = XCTAttachment(screenshot: window.activeDisplayScreenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
