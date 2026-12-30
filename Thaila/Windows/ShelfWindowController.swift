import AppKit
import Combine
import QuickLookUI
import SwiftUI

final class ShelfWindowController: NSWindowController, NSWindowDelegate, QLPreviewPanelDataSource {
    private static let compactSize = NSSize(width: 196, height: 196)
    private static let expandedGridSize = NSSize(width: 420, height: 300)
    private static let expandedListSize = NSSize(width: 420, height: 420)

    let store: ShelfStore
    var onOpenSettings: ((SettingsView.SettingsSection) -> Void)?

    private var keyMonitor: Any?
    private var globalClickMonitor: Any?
    private var appResignObserver: NSObjectProtocol?
    private var workspaceActivateObserver: NSObjectProtocol?
    private var previewURLs: [URL] = []
    private var actionMenu: ThailaActionMenu?
    private var isShowingActionMenu = false
    private var isDraggingOut = false
    private var openedForDrag = false
    private var cancellables = Set<AnyCancellable>()

    init(store: ShelfStore) {
        self.store = store
        let panel = ThailaPanel(
            contentRect: NSRect(origin: .zero, size: Self.compactSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Thaila"
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.minSize = NSSize(width: 180, height: 180)
        panel.contentAspectRatio = NSSize(width: 1, height: 1)

        super.init(window: panel)
        panel.delegate = self

        let container = ShelfDropContainerView(
            rootView: AnyView(
                ShelfPanelView(
                    store: store,
                    onClose: { [weak self] in
                        self?.hide()
                    },
                    onQuickLook: { [weak self] urls in
                        self?.presentQuickLook(urls: urls)
                    },
                    onDockToEdge: { [weak self] in
                        self?.dockToNearestEdge()
                    },
                    onCustomize: { [weak self] in
                        self?.onOpenSettings?(.customize)
                    },
                    onSettings: { [weak self] in
                        self?.onOpenSettings?(.general)
                    },
                    onShowActionMenu: { [weak self] in
                        self?.showActionMenu()
                    },
                    onShowSortMenu: { [weak self] in
                        self?.showSortMenu()
                    },
                    onDragOutBegan: { [weak self] in
                        self?.handleDragOutBegan()
                    },
                    onDragOutCompleted: { [weak self] items, succeeded in
                        self?.handleDragOutCompleted(items: items, succeeded: succeeded)
                    }
                )
            )
        )
        container.onDrop = { [weak self] items in
            self?.openedForDrag = false
            self?.store.add(items)
        }
        container.onTargetingChange = { [weak self] targeted in
            self?.store.isDropTargeted = targeted
        }
        container.onHoverChange = { [weak self] hovered in
            self?.store.isPanelHovered = hovered
        }
        panel.contentView = container
        panel.invalidateShadow()

        Publishers.CombineLatest(
            store.$isCollectionExpanded.removeDuplicates(),
            store.$expandedViewMode.removeDuplicates()
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] expanded, viewMode in
            self?.resizeForExpansion(expanded, viewMode: viewMode)
        }
        .store(in: &cancellables)

        installKeyMonitor()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            guard let self, let panel = self.window, panel.isVisible else { return }
            let location = NSEvent.mouseLocation
            if !panel.frame.contains(location) {
                self.handleFocusLoss(fromOutsideInteraction: true)
            }
        }
        appResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleFocusLoss()
        }
        workspaceActivateObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.bundleIdentifier != Bundle.main.bundleIdentifier {
                self?.handleFocusLoss(fromOutsideInteraction: true)
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
        }
        if let appResignObserver {
            NotificationCenter.default.removeObserver(appResignObserver)
        }
        if let workspaceActivateObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceActivateObserver)
        }
    }

    func toggle() {
        guard let panel = window else { return }
        if panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        guard let panel = window else { return }
        openedForDrag = false
        panel.alphaValue = 1
        applyConfiguredPosition(referencePoint: NSEvent.mouseLocation)
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)
        panel.invalidateShadow()
    }

    func activate() {
        guard let panel = window else { return }
        openedForDrag = false
        panel.alphaValue = 1
        applyConfiguredPosition(referencePoint: NSEvent.mouseLocation)
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.makeFirstResponder(nil)
        panel.invalidateShadow()
    }

    /// Shows the shelf during an active drag without taking key focus or
    /// activating the app, so the drag session is not interrupted.
    func showForDrag(at point: CGPoint) {
        guard let panel = window else { return }
        openedForDrag = true
        panel.alphaValue = 1
        applyConfiguredPosition(referencePoint: point)
        panel.orderFrontRegardless()
        panel.invalidateShadow()
    }

    /// Called shortly after an external drag session ends to dismiss a
    /// drag-triggered panel if nothing was dropped onto it.
    func handleDragSessionEnded() {
        guard openedForDrag else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, let panel = self.window, panel.isVisible else { return }
            self.openedForDrag = false
            guard !panel.isKeyWindow, !self.isShowingActionMenu, !self.isDraggingOut else { return }
            guard self.store.activeShelf.items.isEmpty else { return }
            switch ThailaPreferences.panelVisibilityMode {
            case .alwaysVisible:
                if ThailaPreferences.dropActivationMode == .onFileDrag {
                    self.hide(animated: true)
                }
            case .untilDraggedOut, .keepAfterDragOut:
                self.hide(animated: true)
            }
        }
    }

    private func handleDragOutBegan() {
        isDraggingOut = true
    }

    private func handleDragOutCompleted(items: [ShelfItem], succeeded: Bool) {
        isDraggingOut = false
        guard succeeded, !items.isEmpty else {
            handleFocusLoss()
            return
        }
        guard ThailaPreferences.panelVisibilityMode == .untilDraggedOut else {
            return
        }
        if store.isActiveShelfCustomSaved {
            // Preserve saved custom shelf contents, but smoothly dismiss once
            // the user finishes dragging items out to their destination.
            hide(animated: true)
        } else {
            let ids = Set(items.map(\.id))
            store.removeItems(withIDs: ids)
            if store.activeShelf.items.isEmpty {
                hide(animated: true)
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        handleFocusLoss()
    }

    func applyVisibilityPreferenceIfNeeded() {
        handleFocusLoss(clearIfConfigured: false)
    }

    private func handleFocusLoss(fromOutsideInteraction: Bool = false, clearIfConfigured: Bool = true) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let panel = self.window, panel.isVisible else { return }
            if !fromOutsideInteraction {
                guard !panel.isKeyWindow else { return }
            }
            guard !self.isShowingActionMenu,
                  !self.openedForDrag,
                  !self.isDraggingOut,
                  !self.store.isDropTargeted else { return }
            if QLPreviewPanel.sharedPreviewPanelExists(),
               let ql = QLPreviewPanel.shared(),
               ql.isVisible {
                return
            }
            if clearIfConfigured,
               ThailaPreferences.clearFilesOnFocusLoss,
               !self.store.isActiveShelfCustomSaved,
               !self.store.activeShelf.items.isEmpty {
                self.store.clearActive()
            }
            switch ThailaPreferences.panelVisibilityMode {
            case .alwaysVisible:
                break
            case .untilDraggedOut, .keepAfterDragOut:
                // Stay visible while holding files so the user can navigate to
                // the destination app and drag them out; hide when empty.
                if self.store.activeShelf.items.isEmpty {
                    self.hide(animated: true)
                }
            }
        }
    }

    /// Snaps the panel to the nearest screen edge and remembers that docked
    /// position for future presentations.
    func dockToNearestEdge() {
        guard let panel = window else { return }
        let frame = panel.frame
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { NSMouseInRect(center, $0.frame, false) }
            ?? NSScreen.screens.first { $0.frame.intersects(frame) }
            ?? NSScreen.main
        guard let screen else { return }
        let visible = screen.visibleFrame
        let distances: [(PanelPosition, CGFloat)] = [
            (.leftEdge, frame.minX - visible.minX),
            (.rightEdge, visible.maxX - frame.maxX),
            (.bottomEdge, frame.minY - visible.minY),
            (.topEdge, visible.maxY - frame.maxY),
        ]
        if let nearest = distances.min(by: { $0.1 < $1.1 }) {
            ThailaPreferences.panelPosition = nearest.0
            ThailaPreferences.panelScreenID = screen.thailaScreenID
            NotificationCenter.default.post(name: .thailaPanelPositionChanged, object: nil)
        }
        applyConfiguredPosition(referencePoint: center)
    }

    func hide(animated: Bool = false) {
        openedForDrag = false
        isDraggingOut = false
        store.isDropTargeted = false
        store.isPanelHovered = false
        closeQuickLook()
        guard let panel = window, panel.isVisible else { return }
        if animated {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.16
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 0
            }, completionHandler: { [weak panel] in
                guard let panel else { return }
                if panel.alphaValue < 0.05 {
                    panel.orderOut(nil)
                    panel.alphaValue = 1
                }
            })
        } else {
            panel.orderOut(nil)
            panel.alphaValue = 1
        }
    }

    private func resizeForExpansion(_ expanded: Bool, viewMode: ExpandedViewMode) {
        guard let panel = window else { return }
        if expanded {
            panel.resizeIncrements = NSSize(width: 1, height: 1)
        } else {
            panel.contentAspectRatio = NSSize(width: 1, height: 1)
        }
        let target: NSSize
        if expanded {
            target = viewMode == .list ? Self.expandedListSize : Self.expandedGridSize
        } else {
            target = Self.compactSize
        }
        let current = panel.frame
        guard abs(current.width - target.width) > 1 || abs(current.height - target.height) > 1 else { return }
        let margin: CGFloat = 12
        // Anchor the top edge when resizing between expanded grid and list so
        // the header controls stay under the user's cursor.
        let originX = current.midX - target.width / 2
        let originY = expanded && current.width > 300
            ? current.maxY - target.height
            : current.midY - target.height / 2
        var origin = NSPoint(x: originX, y: originY)
        if let screen = panel.screen ?? NSScreen.main {
            let visible = screen.visibleFrame
            origin.x = min(max(origin.x, visible.minX + margin), visible.maxX - target.width - margin)
            origin.y = min(max(origin.y, visible.minY + margin), visible.maxY - target.height - margin)
        }
        panel.setFrame(NSRect(origin: origin, size: target), display: true, animate: panel.isVisible)
        panel.invalidateShadow()
    }

    private func showActionMenu() {
        guard let window, let view = window.contentView else { return }
        let menu = ShelfActionMenuBuilder.makeMenu(
            store: store,
            onQuickLook: { [weak self] urls in
                self?.presentQuickLook(urls: urls)
            },
            onDockToEdge: { [weak self] in
                self?.dockToNearestEdge()
            },
            onCustomize: { [weak self] in
                self?.onOpenSettings?(.customize)
            },
            onSettings: { [weak self] in
                self?.onOpenSettings?(.general)
            }
        )
        actionMenu = menu
        isShowingActionMenu = true
        let isExpanded = store.isCollectionExpanded && store.activeShelf.items.count > 1
        let point = isExpanded
            ? NSPoint(x: view.bounds.maxX - 154, y: view.bounds.maxY - 46)
            : NSPoint(x: view.bounds.maxX - 38, y: view.bounds.maxY - 40)
        DispatchQueue.main.async { [weak self, weak view] in
            guard let view else { return }
            NSApp.activate(ignoringOtherApps: true)
            menu.popUp(positioning: nil, at: point, in: view)
            self?.actionMenu = nil
            self?.isShowingActionMenu = false
        }
    }

    private func showSortMenu() {
        guard let window, let view = window.contentView else { return }
        let menu = ThailaActionMenu(title: "Sort By")
        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        for option in ShelfSortOption.allCases {
            let target = MenuActionTarget { [weak self] in
                self?.store.sortActiveShelf(by: option)
            }
            menu.retainedTargets.append(target)
            let item = NSMenuItem(title: option.title, action: #selector(MenuActionTarget.invoke), keyEquivalent: "")
            item.target = target
            item.state = store.activeSortOption == option ? .on : .off
            let image = NSImage(systemSymbolName: option.systemImage, accessibilityDescription: nil)?
                .withSymbolConfiguration(symbolConfig)
            image?.isTemplate = true
            item.setVisibleImage(image)
            menu.addItem(item)
        }
        actionMenu = menu
        isShowingActionMenu = true
        let point = NSPoint(x: view.bounds.maxX - 118, y: view.bounds.maxY - 46)
        DispatchQueue.main.async { [weak self, weak view] in
            guard let view else { return }
            NSApp.activate(ignoringOtherApps: true)
            menu.popUp(positioning: nil, at: point, in: view)
            self?.actionMenu = nil
            self?.isShowingActionMenu = false
        }
    }

    func applyPositionPreferenceIfVisible() {
        guard let panel = window, panel.isVisible else { return }
        applyConfiguredPosition(referencePoint: NSEvent.mouseLocation)
    }

    func presentQuickLook(urls: [URL]) {
        guard !urls.isEmpty, let panel = QLPreviewPanel.shared() else { return }
        previewURLs = urls
        NSApp.activate(ignoringOtherApps: true)
        panel.dataSource = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
    }

    func closeQuickLook() {
        previewURLs = []
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible {
            panel.orderOut(nil)
        }
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel) -> Int {
        previewURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel, previewItemAt index: Int) -> QLPreviewItem {
        let url = index < previewURLs.count ? previewURLs[index] : URL(fileURLWithPath: "/")
        return url as NSURL
    }

    private func applyConfiguredPosition(referencePoint: CGPoint) {
        guard let panel = window else { return }
        let position = ThailaPreferences.panelPosition
        let size = panel.frame.size
        let margin: CGFloat = 12

        let screen: NSScreen?
        if position == .nearPointer {
            screen = NSScreen.screens.first { NSMouseInRect(referencePoint, $0.frame, false) } ?? NSScreen.main
        } else if let savedID = ThailaPreferences.panelScreenID,
                  let saved = NSScreen.screens.first(where: { $0.thailaScreenID == savedID }) {
            screen = saved
        } else {
            screen = NSScreen.main ?? NSScreen.screens.first
        }
        guard let screen else { return }
        let visible = screen.visibleFrame

        var x: CGFloat
        var y: CGFloat
        switch position {
        case .nearPointer:
            let gap: CGFloat = 28
            x = referencePoint.x + gap
            if x + size.width > visible.maxX - margin {
                x = referencePoint.x - size.width - gap
            }
            y = referencePoint.y - size.height / 2
        case .center:
            x = visible.midX - size.width / 2
            y = visible.midY - size.height / 2
        case .topLeading:
            x = visible.minX + margin
            y = visible.maxY - size.height - margin
        case .topTrailing:
            x = visible.maxX - size.width - margin
            y = visible.maxY - size.height - margin
        case .bottomLeading:
            x = visible.minX + margin
            y = visible.minY + margin
        case .bottomTrailing:
            x = visible.maxX - size.width - margin
            y = visible.minY + margin
        case .leftEdge:
            x = visible.minX + margin
            y = visible.midY - size.height / 2
        case .rightEdge:
            x = visible.maxX - size.width - margin
            y = visible.midY - size.height / 2
        case .topEdge:
            x = visible.midX - size.width / 2
            y = visible.maxY - size.height - margin
        case .bottomEdge:
            x = visible.midX - size.width / 2
            y = visible.minY + margin
        }

        x = min(max(x, visible.minX + margin), visible.maxX - size.width - margin)
        y = min(max(y, visible.minY + margin), visible.maxY - size.height - margin)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.window, event.window === panel else { return event }
            return self.handleKeyDown(event)
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard let panel = window else { return event }

        // The search field's field editor owns keys while the user is typing in it.
        if let responder = panel.firstResponder, responder is NSTextView {
            return event
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, let key = event.charactersIgnoringModifiers?.lowercased() {
            switch key {
            case "v":
                store.addFromPasteboard()
                return nil
            case "a":
                store.selectAllVisible()
                return nil
            case "c":
                store.copySelectedToPasteboard()
                return nil
            default:
                break
            }
        }

        switch event.keyCode {
        case 51, 117: // delete / forward delete
            if !store.selectedItemIDs.isEmpty {
                store.removeSelected()
                return nil
            }
        case 36: // return
            if !store.selectedItemIDs.isEmpty {
                store.openSelected()
                return nil
            }
        case 49: // space
            if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible {
                closeQuickLook()
                return nil
            }
            let urls = store.selectedQuickLookURLs.isEmpty
                ? store.actionItems.compactMap(\.quickLookURL)
                : store.selectedQuickLookURLs
            if !urls.isEmpty {
                presentQuickLook(urls: urls)
                return nil
            }
        case 53: // escape
            hide()
            return nil
        default:
            break
        }
        return event
    }
}
