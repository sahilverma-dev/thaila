import AppKit
import SwiftUI

/// AppKit-backed interaction layer for a shelf row.
///
/// SwiftUI's `.onDrag` can only supply one `NSItemProvider`, so dragging a
/// multi-item selection needs an `NSDraggingSession` with one `NSDraggingItem`
/// per selected item. This overlay also handles click / ⌘-click / ⇧-click
/// selection, double-click open, hover state, inline action buttons and the
/// context menu while keeping the row's appearance in SwiftUI.
struct RowInteraction: NSViewRepresentable {
    let actionAreaWidth: CGFloat
    let canQuickLook: Bool
    let canReveal: Bool
    let isRowSelected: () -> Bool
    let selectionCount: () -> Int
    let onHoverChange: (Bool) -> Void
    let onModifierSelect: (NSEvent.ModifierFlags) -> Void
    let onPlainSelect: () -> Void
    let onOpen: () -> Void
    let onQuickLook: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void
    let onContextOpen: () -> Void
    let onContextQuickLook: () -> Void
    let onContextCopy: () -> Void
    let onContextReveal: () -> Void
    let onContextRemove: () -> Void
    let onDragItems: () -> [ShelfItem]
    var onDragOutBegan: (() -> Void)? = nil
    var onDragOutCompleted: (([ShelfItem], Bool) -> Void)? = nil

    func makeNSView(context: Context) -> RowInteractionView {
        let view = RowInteractionView()
        configure(view)
        return view
    }

    func updateNSView(_ nsView: RowInteractionView, context: Context) {
        configure(nsView)
    }

    private func configure(_ view: RowInteractionView) {
        view.actionAreaWidth = actionAreaWidth
        view.canQuickLook = canQuickLook
        view.canReveal = canReveal
        view.isRowSelected = isRowSelected
        view.selectionCount = selectionCount
        view.onHoverChange = onHoverChange
        view.onModifierSelect = onModifierSelect
        view.onPlainSelect = onPlainSelect
        view.onOpen = onOpen
        view.onQuickLook = onQuickLook
        view.onReveal = onReveal
        view.onRemove = onRemove
        view.onContextOpen = onContextOpen
        view.onContextQuickLook = onContextQuickLook
        view.onContextCopy = onContextCopy
        view.onContextReveal = onContextReveal
        view.onContextRemove = onContextRemove
        view.onDragItems = onDragItems
        view.onDragOutBegan = onDragOutBegan
        view.onDragOutCompleted = onDragOutCompleted
        view.toolTip = "Double-click to open · Drag out to share · ⌘-click / ⇧-click to select multiple"
    }
}

final class RowInteractionView: NSView, NSDraggingSource {
    var actionAreaWidth: CGFloat = 0
    var canQuickLook = false
    var canReveal = false
    var isRowSelected: (() -> Bool)?
    var selectionCount: (() -> Int)?
    var onHoverChange: ((Bool) -> Void)?
    var onModifierSelect: ((NSEvent.ModifierFlags) -> Void)?
    var onPlainSelect: (() -> Void)?
    var onOpen: (() -> Void)?
    var onQuickLook: (() -> Void)?
    var onReveal: (() -> Void)?
    var onRemove: (() -> Void)?
    var onContextOpen: (() -> Void)?
    var onContextQuickLook: (() -> Void)?
    var onContextCopy: (() -> Void)?
    var onContextReveal: (() -> Void)?
    var onContextRemove: (() -> Void)?
    var onDragItems: (() -> [ShelfItem])?
    var onDragOutBegan: (() -> Void)?
    var onDragOutCompleted: (([ShelfItem], Bool) -> Void)?

    private var mouseDownEvent: NSEvent?
    private var activeDraggedItems: [ShelfItem] = []
    private var pendingCollapse = false
    private var isHovered = false
    private var trackingArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        onHoverChange?(false)
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)

        if event.clickCount == 1, handleTrailingActionClick(at: local) {
            return
        }

        if event.clickCount >= 2 {
            pendingCollapse = false
            mouseDownEvent = nil
            onOpen?()
            return
        }

        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let hasModifier = flags.contains(.command) || flags.contains(.control) || flags.contains(.shift)

        // Track left-mouse drag synchronously inside mouseDown so enclosing
        // SwiftUI ScrollView pan gesture recognizers and window background
        // movement cannot hijack drags started from expanded grid tiles.
        guard let window else {
            applyClickSelection(hasModifier: hasModifier, flags: flags)
            return
        }

        var dragEvent: NSEvent?
        var dragAnchor = local
        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] nextEvent, stop in
            guard let self, let nextEvent else {
                stop.pointee = true
                return
            }
            switch nextEvent.type {
            case .leftMouseDragged:
                let current = self.convert(nextEvent.locationInWindow, from: nil)
                if hypot(current.x - local.x, current.y - local.y) > 4 {
                    dragEvent = nextEvent
                    dragAnchor = current
                    stop.pointee = true
                }
            case .leftMouseUp:
                stop.pointee = true
            default:
                break
            }
        }

        if let dragEvent {
            pendingCollapse = false
            mouseDownEvent = nil
            startDraggingSession(with: dragEvent, anchor: dragAnchor)
        } else {
            applyClickSelection(hasModifier: hasModifier, flags: flags)
        }
    }

    private func applyClickSelection(hasModifier: Bool, flags: NSEvent.ModifierFlags) {
        if hasModifier {
            onModifierSelect?(flags)
        } else {
            onPlainSelect?()
        }
        pendingCollapse = false
        mouseDownEvent = nil
    }

    private func startDraggingSession(with downEvent: NSEvent, anchor: CGPoint) {
        guard let items = onDragItems?(), !items.isEmpty else { return }

        var draggingItems: [NSDraggingItem] = []
        for (index, item) in items.enumerated() {
            let pasteboardItem = ShelfPasteboard.draggingPasteboardItem(for: item)
            let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            let offset = CGFloat(min(index, 4)) * 3
            let dragImage = index < 5 ? item.previewImage(maxPixel: 256) : item.icon
            let maxDimension: CGFloat = item.supportsThumbnailPreview ? 72 : 48
            let dragSize = aspectFittedDragSize(for: dragImage, maxDimension: maxDimension)
            let originX = anchor.x - dragSize.width / 2 + offset
            let originY = anchor.y - dragSize.height / 2 + offset
            let frame = NSRect(origin: NSPoint(x: originX, y: originY), size: dragSize)
            draggingItem.setDraggingFrame(frame, contents: dragImage)
            draggingItems.append(draggingItem)
        }

        activeDraggedItems = items
        onDragOutBegan?()
        let session = beginDraggingSession(with: draggingItems, event: downEvent, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseDragged(with event: NSEvent) {
        // Handled synchronously in mouseDown via window.trackEvents.
    }

    override func mouseUp(with event: NSEvent) {
        pendingCollapse = false
        mouseDownEvent = nil
    }

    override func rightMouseDown(with event: NSEvent) {
        pendingCollapse = false
        mouseDownEvent = nil

        if !(isRowSelected?() ?? false) {
            onPlainSelect?()
        }

        let menu = NSMenu()
        menu.addItem(menuItem("Open", "arrow.up.forward.app", #selector(menuOpen)))
        if canQuickLook {
            menu.addItem(menuItem("Quick Look", "eye", #selector(menuQuickLook)))
        }
        menu.addItem(menuItem("Copy", "doc.on.doc", #selector(menuCopy)))
        if canReveal {
            menu.addItem(menuItem("Reveal in Finder", "folder", #selector(menuReveal)))
        }
        menu.addItem(.separator())
        menu.addItem(menuItem("Remove", "trash", #selector(menuRemove)))
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    private func handleTrailingActionClick(at local: CGPoint) -> Bool {
        guard isHovered || (isRowSelected?() ?? false) else { return false }
        guard local.x >= bounds.width - actionAreaWidth else { return false }
        guard abs(local.y - bounds.height / 2) <= 16 else { return false }

        // Buttons are laid out right-to-left: remove, reveal, quick look.
        let centersFromRight: [CGFloat] = [22, 56, 90]
        for (index, distance) in centersFromRight.enumerated() {
            let centerX = bounds.width - distance
            guard abs(local.x - centerX) <= 13 else { continue }
            switch index {
            case 0:
                onRemove?()
                return true
            case 1:
                if canReveal {
                    onReveal?()
                    return true
                }
            case 2:
                if canQuickLook {
                    onQuickLook?()
                    return true
                }
            default:
                break
            }
        }
        return false
    }

    private func menuItem(_ title: String, _ symbolName: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        item.setVisibleImage(image)
        return item
    }

    @objc private func menuOpen() { onContextOpen?() }
    @objc private func menuQuickLook() { onContextQuickLook?() }
    @objc private func menuCopy() { onContextCopy?() }
    @objc private func menuReveal() { onContextReveal?() }
    @objc private func menuRemove() { onContextRemove?() }

    // MARK: - NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let items = activeDraggedItems
        activeDraggedItems = []
        let droppedOutside = operation != [] && !(window?.frame.contains(screenPoint) ?? false)
        onDragOutCompleted?(items, droppedOutside)
    }
}

/// AppKit interaction layer for stacked group tiles: a plain click expands the
/// group, while dragging starts a multi-item `NSDraggingSession` for every file
/// in the group directly from the compact panel (even when unfocused).
struct GroupInteraction: NSViewRepresentable {
    let tooltip: String
    let onHoverChange: (Bool) -> Void
    let onClick: () -> Void
    let onDragItems: () -> [ShelfItem]
    let onDragOutBegan: () -> Void
    let onDragOutCompleted: ([ShelfItem], Bool) -> Void

    func makeNSView(context: Context) -> GroupInteractionView {
        let view = GroupInteractionView()
        configure(view)
        return view
    }

    func updateNSView(_ nsView: GroupInteractionView, context: Context) {
        configure(nsView)
    }

    private func configure(_ view: GroupInteractionView) {
        view.toolTip = tooltip
        view.onHoverChange = onHoverChange
        view.onClick = onClick
        view.onDragItems = onDragItems
        view.onDragOutBegan = onDragOutBegan
        view.onDragOutCompleted = onDragOutCompleted
    }
}

final class GroupInteractionView: NSView, NSDraggingSource {
    var onHoverChange: ((Bool) -> Void)?
    var onClick: (() -> Void)?
    var onDragItems: (() -> [ShelfItem])?
    var onDragOutBegan: (() -> Void)?
    var onDragOutCompleted: (([ShelfItem], Bool) -> Void)?

    private var mouseDownEvent: NSEvent?
    private var activeDraggedItems: [ShelfItem] = []
    private var trackingArea: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }

    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard let window else {
            onClick?()
            return
        }

        var dragEvent: NSEvent?
        var dragAnchor = start
        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] nextEvent, stop in
            guard let self, let nextEvent else {
                stop.pointee = true
                return
            }
            switch nextEvent.type {
            case .leftMouseDragged:
                let current = self.convert(nextEvent.locationInWindow, from: nil)
                if hypot(current.x - start.x, current.y - start.y) > 4 {
                    dragEvent = nextEvent
                    dragAnchor = current
                    stop.pointee = true
                }
            case .leftMouseUp:
                stop.pointee = true
            default:
                break
            }
        }

        if let dragEvent {
            guard let items = onDragItems?(), !items.isEmpty else { return }

            var draggingItems: [NSDraggingItem] = []
            for (index, item) in items.enumerated() {
                let pasteboardItem = ShelfPasteboard.draggingPasteboardItem(for: item)
                let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
                let offset = CGFloat(min(index, 4)) * 4
                let dragImage = index < 5 ? item.previewImage(maxPixel: 256) : item.icon
                let maxDimension: CGFloat = item.supportsThumbnailPreview ? 72 : 48
                let dragSize = aspectFittedDragSize(for: dragImage, maxDimension: maxDimension)
                let originX = dragAnchor.x - dragSize.width / 2 + offset
                let originY = dragAnchor.y - dragSize.height / 2 + offset
                let frame = NSRect(origin: NSPoint(x: originX, y: originY), size: dragSize)
                draggingItem.setDraggingFrame(frame, contents: dragImage)
                draggingItems.append(draggingItem)
            }

            activeDraggedItems = items
            onDragOutBegan?()
            let session = beginDraggingSession(with: draggingItems, event: dragEvent, source: self)
            session.animatesToStartingPositionsOnCancelOrFail = true
        } else {
            onClick?()
        }
    }

    override func mouseDragged(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        mouseDownEvent = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        [.copy, .generic]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let items = activeDraggedItems
        activeDraggedItems = []
        let droppedOutside = operation != [] && !(window?.frame.contains(screenPoint) ?? false)
        onDragOutCompleted?(items, droppedOutside)
    }
}

/// Computes a drag-preview frame size that fits within `maxDimension` while
/// preserving the image's natural aspect ratio so thumbnails never stretch.
private func aspectFittedDragSize(for image: NSImage, maxDimension: CGFloat) -> NSSize {
    let raw = image.size
    guard raw.width > 0, raw.height > 0 else {
        return NSSize(width: maxDimension, height: maxDimension)
    }
    let scale = min(maxDimension / raw.width, maxDimension / raw.height)
    let width = max(16, (raw.width * scale).rounded())
    let height = max(16, (raw.height * scale).rounded())
    return NSSize(width: width, height: height)
}

/// Transparent background handle that lets the user drag the floating box from
/// empty areas (header space, margins, empty drop box, or blank space around
/// expanded tiles) without enabling `isMovableByWindowBackground`, which would
/// cause WindowServer to hijack drags started on expanded file tiles.
struct WindowDragHandle: NSViewRepresentable {
    var onEmptyClick: (() -> Void)? = nil

    func makeNSView(context: Context) -> WindowDragHandleView {
        let view = WindowDragHandleView()
        view.onEmptyClick = onEmptyClick
        return view
    }

    func updateNSView(_ nsView: WindowDragHandleView, context: Context) {
        nsView.onEmptyClick = onEmptyClick
    }
}

final class WindowDragHandleView: NSView {
    var onEmptyClick: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let window else {
            onEmptyClick?()
            return
        }
        let start = convert(event.locationInWindow, from: nil)
        var didMove = false
        window.trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: NSEvent.foreverDuration,
            mode: .eventTracking
        ) { [weak self] nextEvent, stop in
            guard let self, let nextEvent else {
                stop.pointee = true
                return
            }
            switch nextEvent.type {
            case .leftMouseDragged:
                let current = self.convert(nextEvent.locationInWindow, from: nil)
                if hypot(current.x - start.x, current.y - start.y) > 3 {
                    didMove = true
                    stop.pointee = true
                }
            case .leftMouseUp:
                stop.pointee = true
            default:
                break
            }
        }
        if didMove {
            window.performDrag(with: event)
        } else {
            onEmptyClick?()
        }
    }
}
