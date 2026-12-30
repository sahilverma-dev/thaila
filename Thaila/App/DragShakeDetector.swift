import AppKit
import QuartzCore

/// Monitors active drag sessions to summon the floating shelf either when a
/// file drag starts or when the pointer is shaken while dragging.
///
/// Uses only public, permission-free state queries (`NSEvent.pressedMouseButtons`,
/// `NSEvent.mouseLocation`, and `NSPasteboard(name: .drag).changeCount`) sampled
/// on the main run loop, so it works while another app owns the drag session
/// without requiring Accessibility permission.
final class DragShakeDetector {
    var onShake: ((CGPoint) -> Void)?
    var onDragEnded: (() -> Void)?
    var shouldIgnorePoint: ((CGPoint) -> Bool)?

    /// Horizontal/vertical shake thresholds. Three direction reversals within
    /// the window (a quick right-left-right-left wiggle) triggers the shelf.
    private let reversalDistance: CGFloat = 26
    private let requiredReversals = 3
    private let shakeWindow: CFTimeInterval = 0.9
    private let autoShowDragDistance: CGFloat = 14
    private let sampleInterval: TimeInterval = 1.0 / 60.0

    private struct AxisTracker {
        private var direction = 0
        private var startValue: CGFloat = 0
        private var extreme: CGFloat = 0
        private var reversals: [CFTimeInterval] = []

        mutating func begin(_ value: CGFloat) {
            direction = 0
            startValue = value
            extreme = value
            reversals.removeAll(keepingCapacity: true)
        }

        mutating func reset(_ value: CGFloat) {
            begin(value)
        }

        mutating func feed(_ value: CGFloat,
                           now: CFTimeInterval,
                           reversalDistance: CGFloat,
                           window: CFTimeInterval) -> Int {
            switch direction {
            case 0:
                if value > startValue + 1.5 {
                    direction = 1
                    extreme = value
                } else if value < startValue - 1.5 {
                    direction = -1
                    extreme = value
                }
            case 1:
                if value > extreme {
                    extreme = value
                } else if value <= extreme - reversalDistance {
                    direction = -1
                    extreme = value
                    reversals.append(now)
                }
            default:
                if value < extreme {
                    extreme = value
                } else if value >= extreme + reversalDistance {
                    direction = 1
                    extreme = value
                    reversals.append(now)
                }
            }
            if !reversals.isEmpty {
                reversals.removeAll { now - $0 > window }
            }
            return reversals.count
        }
    }

    private var timer: Timer?
    private var wasMouseDown = false
    private var armed = true
    private var triggeredDuringPress = false
    private var pressOrigin = CGPoint.zero
    private var initialDragChangeCount = 0
    private var lastPoint = CGPoint.zero
    private var xTracker = AxisTracker()
    private var yTracker = AxisTracker()

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: sampleInterval, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    deinit {
        stop()
    }

    private func tick() {
        let isDown = (NSEvent.pressedMouseButtons & 1) != 0
        guard isDown else {
            if wasMouseDown {
                wasMouseDown = false
                armed = true
                if triggeredDuringPress {
                    triggeredDuringPress = false
                    onDragEnded?()
                }
            }
            return
        }

        let point = NSEvent.mouseLocation
        let now = CACurrentMediaTime()
        let mode = ThailaPreferences.dropActivationMode
        let dragPasteboard = NSPasteboard(name: .drag)

        guard wasMouseDown else {
            wasMouseDown = true
            triggeredDuringPress = false
            pressOrigin = point
            initialDragChangeCount = dragPasteboard.changeCount
            let startedInsideShelf = shouldIgnorePoint?(point) ?? false
            armed = mode != .manualOnly && !startedInsideShelf
            lastPoint = point
            xTracker.begin(point.x)
            yTracker.begin(point.y)
            return
        }

        guard armed, mode != .manualOnly else {
            lastPoint = point
            return
        }

        if let shouldIgnorePoint, shouldIgnorePoint(point) {
            lastPoint = point
            xTracker.reset(point.x)
            yTracker.reset(point.y)
            return
        }

        switch mode {
        case .manualOnly:
            lastPoint = point

        case .onFileDrag:
            lastPoint = point
            let dragStarted = dragPasteboard.changeCount != initialDragChangeCount
            let movedEnough = hypot(point.x - pressOrigin.x, point.y - pressOrigin.y) >= autoShowDragDistance
            if dragStarted && movedEnough && PasteboardReader.canRead(dragPasteboard) {
                armed = false
                triggeredDuringPress = true
                onShake?(point)
            }

        case .shakeWhileDragging:
            let xReversals = xTracker.feed(point.x, now: now, reversalDistance: reversalDistance, window: shakeWindow)
            let yReversals = yTracker.feed(point.y, now: now, reversalDistance: reversalDistance, window: shakeWindow)
            lastPoint = point

            if xReversals >= requiredReversals || yReversals >= requiredReversals {
                armed = false
                triggeredDuringPress = true
                xTracker.reset(point.x)
                yTracker.reset(point.y)
                onShake?(point)
            }
        }
    }
}
