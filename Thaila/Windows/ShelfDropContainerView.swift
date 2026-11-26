import AppKit
import SwiftUI

/// Root view of the shelf panel: a native translucent surface
/// (`NSGlassEffectView`) directly hosting the SwiftUI shelf UI, plus AppKit
/// drag destination and hover tracking. Subclassing `NSGlassEffectView`
/// directly avoids an outer rectangular wrapper `NSView`, keeping the panel's
/// window shadow and focused edge strictly aligned to `cornerRadius`.
final class ShelfDropContainerView: NSGlassEffectView {
    static let cornerRadius: CGFloat = 26

    var onDrop: (([ShelfItem]) -> Void)?
    var onTargetingChange: ((Bool) -> Void)?
    var onHoverChange: ((Bool) -> Void)?

    private let hostingView: NSView
    private var hoverTrackingArea: NSTrackingArea?

    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }

    init(rootView: AnyView) {
        hostingView = NSHostingView(rootView: rootView)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.cornerRadius = Self.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        registerForDraggedTypes(PasteboardReader.supportedTypes)

        style = .regular
        cornerRadius = Self.cornerRadius
        tintColor = NSColor(calibratedWhite: 0.05, alpha: 0.78)
        if #available(macOS 27.0, *) {
            effectIsInteractive = true
        }

        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.translatesAutoresizingMaskIntoConstraints = true
        hostingView.autoresizingMask = [.width, .height]
        contentView = hostingView
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func drawFocusRingMask() {}

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverChange?(true)
    }

    override func mouseExited(with event: NSEvent) {
        onHoverChange?(false)
    }

    override func layout() {
        super.layout()
        hostingView.frame = bounds
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil, PasteboardReader.canRead(sender.draggingPasteboard) else { return [] }
        onTargetingChange?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource == nil else { return [] }
        return PasteboardReader.canRead(sender.draggingPasteboard) ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onTargetingChange?(false)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onTargetingChange?(false)
        guard sender.draggingSource == nil else { return false }
        let items = PasteboardReader.items(from: sender.draggingPasteboard)
        guard !items.isEmpty else { return false }
        onDrop?(items)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        onTargetingChange?(false)
    }
}
