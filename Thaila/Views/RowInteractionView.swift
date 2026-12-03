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
        if flags.contains(.command) || flags.contains(.control) || flags.contains(.shift) {
            pendingCollapse = false
            onModifierSelect?(flags)
        } else {
            let selected = isRowSelected?() ?? false
            let count = selectionCount?() ?? 0
            if selected && count > 1 {
                // Keep the multi-selection intact until mouseUp so dragging a
                // selected row drags every selected item. A plain click without
                // a drag collapses the selection on mouseUp instead.
                pendingCollapse = true
            } else {
                onPlainSelect?()
                pendingCollapse = false
            }
        }
        mouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent else { return }
        let start = convert(down.locationInWindow, from: nil)
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - start.x, current.y - start.y) > 4 else { return }

        pendingCollapse = false
        mouseDownEvent = nil

        guard let items = onDragItems?(), !items.isEmpty else { return }

        var draggingItems: [NSDraggingItem] = []
        for (index, item) in items.enumerated() {
            let pasteboardItem = ShelfPasteboard.draggingPasteboardItem(for: item)
            let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            let offset = CGFloat(min(index, 4)) * 3
            let frame = NSRect(x: 8 + offset, y: max(4, bounds.height - 44) + offset, width: 34, height: 34)
            let dragImage = index < 5 ? item.previewImage(maxPixel: 128) : item.icon
            draggingItem.setDraggingFrame(frame, contents: dragImage)
            draggingItems.append(draggingItem)
        }

        activeDraggedItems = items
        onDragOutBegan?()
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        if pendingCollapse {
            onPlainSelect?()
        }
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
        item.image = image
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
        mouseDownEvent = event
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = mouseDownEvent else { return }
        let start = convert(down.locationInWindow, from: nil)
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - start.x, current.y - start.y) > 4 else { return }

        mouseDownEvent = nil
        guard let items = onDragItems?(), !items.isEmpty else { return }

        var draggingItems: [NSDraggingItem] = []
        for (index, item) in items.enumerated() {
            let pasteboardItem = ShelfPasteboard.draggingPasteboardItem(for: item)
            let draggingItem = NSDraggingItem(pasteboardWriter: pasteboardItem)
            let offset = CGFloat(min(index, 4)) * 4
            let frame = NSRect(
                x: max(8, bounds.midX - 20) + offset,
                y: max(8, bounds.midY - 20) + offset,
                width: 40,
                height: 40
            )
            let dragImage = index < 5 ? item.previewImage(maxPixel: 128) : item.icon
            draggingItem.setDraggingFrame(frame, contents: dragImage)
            draggingItems.append(draggingItem)
        }

        activeDraggedItems = items
        onDragOutBegan?()
        let session = beginDraggingSession(with: draggingItems, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    override func mouseUp(with event: NSEvent) {
        if mouseDownEvent != nil {
            mouseDownEvent = nil
            onClick?()
        }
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
