#if os(macOS)
import AppKit
import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    /// Global "quick capture" hotkey, ⌃⌥N by default; changeable in Settings.
    static let quickCapture = Self("quickCapture", default: .init(.n, modifiers: [.control, .option]))
}

@MainActor
enum GlobalHotKeys {
    static func register() {
        KeyboardShortcuts.onKeyUp(for: .quickCapture) {
            Task { @MainActor in QuickCapturePanel.shared.toggle() }
        }
    }
}

/// Spotlight-style floating window for quick capture, opened by the global hotkey,
/// the menu bar panel, ⌘K, or the Control Center control.
@MainActor
final class QuickCapturePanel {
    static let shared = QuickCapturePanel()

    private var panel: CapturePanel?

    func toggle() {
        if let panel, panel.isVisible, panel.isKeyWindow {
            panel.close()
        } else {
            show()
        }
    }

    func show() {
        guard case let .success(container) = AppContainer.shared else {
            NSApp.activate()
            return
        }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        // Fresh content each time: empty field, focused, no list from last time.
        let hosting = NSHostingController(
            rootView: QuickCaptureView()
                .padding(16)
                .frame(width: 520)
                .modelContainer(container)
        )
        hosting.sizingOptions = .preferredContentSize
        panel.contentViewController = hosting
        if !panel.isVisible { panel.center() }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func makePanel() -> CapturePanel {
        let panel = CapturePanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 120),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        panel.title = "快速记录"
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        return panel
    }
}

final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }

    /// Esc closes the panel.
    override func cancelOperation(_ sender: Any?) {
        close()
    }
}
#endif
