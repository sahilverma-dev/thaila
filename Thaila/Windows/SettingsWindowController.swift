import AppKit
import SwiftUI

private final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown,
           let recorder = ShortcutRecorder.activeRecorder,
           recorder.handleKeyEvent(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class SettingsWindowController: NSWindowController {
    private let navigation = SettingsNavigation()

    init(store: ShelfStore, shortcutStore: ShortcutStore) {
        let window = SettingsWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 760, height: 480)
        window.center()
        super.init(window: window)
        let hostingController = NSHostingController(
            rootView: SettingsView(store: store, shortcutStore: shortcutStore, navigation: navigation)
        )
        window.contentViewController = hostingController
        window.setContentSize(NSSize(width: 780, height: 520))
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present(section: SettingsView.SettingsSection = .general) {
        navigation.section = section
        guard let window else { return }
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
