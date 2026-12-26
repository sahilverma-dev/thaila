import AppKit
import SwiftUI

final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    var onComplete: (() -> Void)?
    var onOpenShortcuts: (() -> Void)?

    private var didFinish = false

    init(shortcutStore: ShortcutStore) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Thaila"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self

        let hostingController = NSHostingController(
            rootView: OnboardingView(
                shortcutStore: shortcutStore,
                onOpenShortcuts: { [weak self] in
                    self?.onOpenShortcuts?()
                },
                onComplete: { [weak self] in
                    self?.complete()
                }
            )
        )
        window.contentViewController = hostingController
        window.setContentSize(NSSize(width: 560, height: 500))
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        didFinish = false
        guard let window else { return }
        window.center()
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func complete() {
        guard !didFinish else { return }
        didFinish = true
        ThailaPreferences.hasCompletedOnboarding = true
        window?.close()
        onComplete?()
    }

    func windowWillClose(_ notification: Notification) {
        if !didFinish {
            didFinish = true
            ThailaPreferences.hasCompletedOnboarding = true
            onComplete?()
        }
    }
}
