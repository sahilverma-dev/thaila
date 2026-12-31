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

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let navigation = SettingsNavigation()
    private weak var observedSidebarItem: NSSplitViewItem?
    private var sidebarObservations: [NSKeyValueObservation] = []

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
        window.delegate = self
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

    private static let sidebarMinWidth: CGFloat = 190
    private static let sidebarMaxWidth: CGFloat = 250

    func present(section: SettingsView.SettingsSection = .general) {
        navigation.section = section
        guard let window else { return }
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { [weak self] in
            self?.enforceSidebarConstraints()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.enforceSidebarConstraints()
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        enforceSidebarConstraints()
    }

    func windowDidResize(_ notification: Notification) {
        enforceSidebarConstraints()
    }

    /// Enforces hard min/max width and non-collapsibility on the underlying
    /// `NSSplitViewController` sidebar item backing SwiftUI's `NavigationSplitView`.
    private func enforceSidebarConstraints() {
        guard let rootView = window?.contentView else { return }
        if let splitController = findSplitViewController(in: window?.contentViewController),
           let sidebarItem = splitController.splitViewItems.first {
            applyNonCollapsibleSettings(to: sidebarItem)
            observeSidebarItemIfNeeded(sidebarItem)
        }
        if let splitView = findSplitView(in: rootView),
           let sidebar = splitView.arrangedSubviews.first {
            let width = sidebar.frame.width
            if width < Self.sidebarMinWidth || width > Self.sidebarMaxWidth {
                let clamped = min(max(width, Self.sidebarMinWidth), Self.sidebarMaxWidth)
                splitView.setPosition(clamped, ofDividerAt: 0)
            }
        }
    }

    private func applyNonCollapsibleSettings(to sidebarItem: NSSplitViewItem) {
        if sidebarItem.minimumThickness != Self.sidebarMinWidth {
            sidebarItem.minimumThickness = Self.sidebarMinWidth
        }
        if sidebarItem.maximumThickness != Self.sidebarMaxWidth {
            sidebarItem.maximumThickness = Self.sidebarMaxWidth
        }
        if sidebarItem.canCollapse {
            sidebarItem.canCollapse = false
        }
        if sidebarItem.canCollapseFromWindowResize {
            sidebarItem.canCollapseFromWindowResize = false
        }
        if sidebarItem.isCollapsed {
            sidebarItem.isCollapsed = false
        }
    }

    private func observeSidebarItemIfNeeded(_ sidebarItem: NSSplitViewItem) {
        guard observedSidebarItem !== sidebarItem else { return }
        observedSidebarItem = sidebarItem
        sidebarObservations = [
            sidebarItem.observe(\.canCollapse, options: [.new]) { [weak self] item, _ in
                if item.canCollapse {
                    DispatchQueue.main.async {
                        self?.applyNonCollapsibleSettings(to: item)
                    }
                }
            },
            sidebarItem.observe(\.canCollapseFromWindowResize, options: [.new]) { [weak self] item, _ in
                if item.canCollapseFromWindowResize {
                    DispatchQueue.main.async {
                        self?.applyNonCollapsibleSettings(to: item)
                    }
                }
            },
            sidebarItem.observe(\.isCollapsed, options: [.new]) { [weak self] item, _ in
                if item.isCollapsed {
                    DispatchQueue.main.async {
                        self?.applyNonCollapsibleSettings(to: item)
                    }
                }
            },
        ]
    }

    private func findSplitViewController(in controller: NSViewController?) -> NSSplitViewController? {
        guard let controller else { return nil }
        if let split = controller as? NSSplitViewController {
            return split
        }
        for child in controller.children {
            if let found = findSplitViewController(in: child) {
                return found
            }
        }
        return nil
    }

    private func findSplitView(in view: NSView) -> NSSplitView? {
        if let split = view as? NSSplitView {
            return split
        }
        for subview in view.subviews {
            if let found = findSplitView(in: subview) {
                return found
            }
        }
        return nil
    }
}
