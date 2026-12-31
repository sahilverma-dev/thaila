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
    private let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.sahilver.dev.thaila.filePromises"
        queue.qualityOfService = .userInitiated
        return queue
    }()

    override var focusRingType: NSFocusRingType {
        get { .none }
        set {}
    }

    init(rootView: AnyView) {
        hostingView = NSHostingView(rootView: rootView)
        super.init(frame: .zero)
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        layer?.cornerRadius = Self.cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        registerForDraggedTypes(PasteboardReader.supportedTypes)

        style = .regular
        cornerRadius = Self.cornerRadius
        tintColor = NSColor(calibratedWhite: 0.08, alpha: 0.42)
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
        let pasteboard = sender.draggingPasteboard

        // 1. Local files on disk (Finder, Desktop, etc.)
        let localFiles = PasteboardReader.localFileItems(from: pasteboard)
        if !localFiles.isEmpty {
            onDrop?(localFiles)
            return true
        }

        // 2. File promises (Safari, Chrome, Photos, Mail dragged images/files)
        let receivers = PasteboardReader.filePromiseReceivers(from: pasteboard)
        if !receivers.isEmpty {
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent("ThailaDrops", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

            let fallbackRemoteURL = PasteboardReader.remoteImageURL(from: pasteboard)
            let group = DispatchGroup()
            let lock = NSLock()
            var received: [ShelfItem] = []

            for receiver in receivers {
                group.enter()
                receiver.receivePromisedFiles(atDestination: destination, options: [:], operationQueue: promiseQueue) { url, error in
                    defer { group.leave() }
                    guard error == nil else { return }
                    let item = PasteboardReader.shelfItem(fromPromisedFileAt: url)
                    lock.lock()
                    received.append(item)
                    lock.unlock()
                }
            }

            group.notify(queue: .main) { [weak self] in
                if !received.isEmpty {
                    self?.onDrop?(received)
                } else if let fallbackRemoteURL {
                    Task {
                        if let downloaded = await PasteboardReader.downloadRemoteImage(from: fallbackRemoteURL) {
                            await MainActor.run { self?.onDrop?([downloaded]) }
                        } else {
                            await MainActor.run { self?.onDrop?([ShelfItem(kind: .link(urlString: fallbackRemoteURL.absoluteString))]) }
                        }
                    }
                }
            }
            return true
        }

        // 3. Direct image data on the pasteboard (PNG, JPEG, WebP, GIF, HEIC, TIFF, data URI)
        if let imageItem = PasteboardReader.directImageItem(from: pasteboard) {
            onDrop?([imageItem])
            return true
        }

        // 4. Remote image URL dragged from a browser (<img src="..."> or direct image link)
        if let remoteURL = PasteboardReader.remoteImageURL(from: pasteboard) {
            let fallbackItems = PasteboardReader.items(from: pasteboard)
            Task { [weak self] in
                if let downloaded = await PasteboardReader.downloadRemoteImage(from: remoteURL) {
                    await MainActor.run { self?.onDrop?([downloaded]) }
                } else if !fallbackItems.isEmpty {
                    await MainActor.run { self?.onDrop?(fallbackItems) }
                } else {
                    await MainActor.run { self?.onDrop?([ShelfItem(kind: .link(urlString: remoteURL.absoluteString))]) }
                }
            }
            return true
        }

        // 5. Web links and text snippets
        let items = PasteboardReader.items(from: pasteboard)
        guard !items.isEmpty else { return false }
        onDrop?(items)
        return true
    }

    override func concludeDragOperation(_ sender: NSDraggingInfo?) {
        onTargetingChange?(false)
    }
}
