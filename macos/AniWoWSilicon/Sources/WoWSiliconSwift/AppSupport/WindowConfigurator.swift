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
        window.setContentSize(NSSize(width: width, height: height))
        window.contentMinSize = NSSize(width: minimumWindowWidth, height: minimumWindowHeight)
        window.styleMask.insert(.resizable)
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
