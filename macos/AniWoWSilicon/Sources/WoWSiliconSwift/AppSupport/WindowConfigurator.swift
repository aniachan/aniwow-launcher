import AppKit
import SwiftUI

struct WindowConfigurator: NSViewRepresentable {
    let title: String
    let width: CGFloat
    let height: CGFloat

    final class Coordinator {
        var configured = false
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            configureWindow(for: view, coordinator: context.coordinator)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            configureWindow(for: nsView, coordinator: context.coordinator)
        }
    }

    private func configureWindow(for view: NSView, coordinator: Coordinator) {
        guard let window = view.window ?? NSApp.windows.first else { return }
        guard !coordinator.configured else { return }
        coordinator.configured = true
        window.isMovableByWindowBackground = true
        window.title = title
        let screenFrame = (window.screen ?? NSScreen.main)?.visibleFrame
        let targetWidth = min(width, (screenFrame?.width ?? width) - 48)
        let targetHeight = min(height, (screenFrame?.height ?? height) - 48)
        window.setContentSize(NSSize(width: targetWidth, height: targetHeight))
        window.contentMinSize = NSSize(width: targetWidth, height: targetHeight)
        window.contentMaxSize = NSSize(width: targetWidth, height: targetHeight)
        window.styleMask.remove(.resizable)
        window.collectionBehavior.remove(.fullScreenPrimary)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.center()
        window.delegate = QuitOnCloseWindowDelegate.shared
    }
}

@MainActor
final class QuitOnCloseWindowDelegate: NSObject, NSWindowDelegate {
    static let shared = QuitOnCloseWindowDelegate()

    func windowWillClose(_ notification: Notification) {
        NSApp.terminate(nil)
    }
}
