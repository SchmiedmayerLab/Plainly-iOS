//
// This source file is part of the Plainly iOS open-source project
//
// SPDX-FileCopyrightText: 2026 Stanford University
//
// SPDX-License-Identifier: MIT
//

import PlainlyShared
import SwiftUI
import UIKit


/// Says that Plainly needs an internet connection.
private struct OfflineNotice: View {
    /// Whom to send a participant to who may need help; calling them needs no internet connection.
    let support: Study.SafetySupport?

    @State private var isOfferingHelp = false

    var body: some View {
        ContentUnavailableView {
            Label("OFFLINE_TITLE", systemImage: "wifi.slash")
        } description: {
            Text("OFFLINE_DESCRIPTION")
        } actions: {
            if support != nil {
                Button("SAFETY_GET_HELP") {
                    isOfferingHelp = true
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
        .sheet(isPresented: $isOfferingHelp) {
            if let support {
                ChatSafetySupportView(notice: .unchecked, support: support, urgentCare: nil)
            }
        }
    }
}


/// A window above the app's own, so the offline notice covers its sheets too, which no view inside the app can.
@MainActor
private final class OfflineWindow {
    private var window: UIWindow?
    private weak var previousKeyWindow: UIWindow?

    /// - parameter support: The help to keep within reach while the cover hides the chat that offers it.
    func show(in scene: UIWindowScene, support: Study.SafetySupport?) {
        let notice = OfflineNotice(support: support)
        if let controller = window?.rootViewController as? UIHostingController<OfflineNotice> {
            controller.rootView = notice
            return
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        window.rootViewController = UIHostingController(rootView: notice)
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
    @Environment(ChatSafety.self) private var chatSafety
    @Environment(FHIRInterpretationModule.self) private var interpretationModule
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
            .onChange(of: chatSafety.offersHelp) {
                update()
            }
    }

    private func update() {
        if !connectivity.isOnline, let scene {
            let support = interpretationModule.currentStudy?.study.safetySupport ?? .unitedStates
            offlineWindow.show(in: scene, support: chatSafety.offersHelp ? support : nil)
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
