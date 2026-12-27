//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import SwiftUI
import UIKit


/// Says that Plainly needs an internet connection.
private struct OfflineNotice: View {
    var body: some View {
        ContentUnavailableView(
            "OFFLINE_TITLE",
            systemImage: "wifi.slash",
            description: Text("OFFLINE_DESCRIPTION")
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }
}


/// A window above the app's own, so the offline notice covers its sheets too, which no view inside the app can.
@MainActor
private final class OfflineWindow {
    private var window: UIWindow?
    private weak var previousKeyWindow: UIWindow?

    func show(in scene: UIWindowScene) {
        guard window == nil else {
            return
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: OfflineNotice())
        previousKeyWindow = scene.keyWindow
        window.makeKeyAndVisible()
        self.window = window
    }

    func hide() {
        guard let window else {
            return
        }
        window.isHidden = true
        self.window = nil
        previousKeyWindow?.makeKey()
    }
}


/// Tells which window scene it is shown in.
private final class SceneReportingView: UIView {
    private let onChange: @MainActor (UIWindowScene?) -> Void

    init(onChange: @escaping @MainActor (UIWindowScene?) -> Void) {
        self.onChange = onChange
        super.init(frame: .zero)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        let scene = window?.windowScene
        // Outside of SwiftUI's own update, which a state change during it would disturb.
        Task { @MainActor [onChange] in
            onChange(scene)
        }
    }
}


/// Reports the window scene a view is shown in.
private struct WindowSceneReader: UIViewRepresentable {
    let onChange: @MainActor (UIWindowScene?) -> Void

    func makeUIView(context: Context) -> SceneReportingView {
        SceneReportingView(onChange: onChange)
    }

    func updateUIView(_ uiView: SceneReportingView, context: Context) {}
}


/// Covers the whole app with the offline notice while the device cannot reach the internet.
private struct OfflineCover: ViewModifier {
    @Environment(Connectivity.self) private var connectivity
    @State private var scene: UIWindowScene?
    @State private var offlineWindow = OfflineWindow()

    func body(content: Content) -> some View {
        content
            .background {
                WindowSceneReader { scene = $0 }
            }
            .onChange(of: connectivity.isOnline, initial: true) {
                update()
            }
            .onChange(of: scene) {
                update()
            }
    }

    private func update() {
        if !connectivity.isOnline, let scene {
            offlineWindow.show(in: scene)
        } else {
            offlineWindow.hide()
        }
    }
}


extension View {
    /// Covers the whole app, sheets included, while the device cannot reach the internet, which Plainly needs.
    func coversAppWhileOffline() -> some View {
        modifier(OfflineCover())
    }
}
