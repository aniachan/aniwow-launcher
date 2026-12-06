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

    static func clampedContentSize(
        width: CGFloat,
        height: CGFloat,
        visibleFrame: NSRect?
    ) -> NSSize {
        guard let visibleFrame else {
            return NSSize(width: width, height: height)
        }
        return NSSize(
            width: min(width, max(320, visibleFrame.width - 48)),
            height: min(height, max(320, visibleFrame.height - 48))
        )
    }

    private func configureWindow(for view: NSView, coordinator: Coordinator) {
        guard let window = view.window ?? NSApp.windows.first else { return }
        guard !coordinator.configured else { return }
        coordinator.configured = true
        window.isMovableByWindowBackground = true
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = false
        }
        let screenFrame = (window.screen ?? NSScreen.main)?.visibleFrame
        let targetSize = Self.clampedContentSize(
            width: width,
            height: height,
            visibleFrame: screenFrame
        )
        window.setContentSize(targetSize)
        window.contentMinSize = NSSize(width: min(850, targetSize.width), height: min(500, targetSize.height))
        window.styleMask.insert(.resizable)
        window.collectionBehavior.remove(.fullScreenPrimary)
        window.standardWindowButton(.zoomButton)?.isEnabled = true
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
