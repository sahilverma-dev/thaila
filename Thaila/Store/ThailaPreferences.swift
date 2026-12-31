import AppKit
import Foundation

enum PanelPosition: String, CaseIterable, Identifiable {
    case nearPointer
    case center
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing
    case leftEdge
    case rightEdge
    case topEdge
    case bottomEdge

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nearPointer: return "Near Pointer"
        case .center: return "Center of Screen"
        case .topLeading: return "Top Left"
        case .topTrailing: return "Top Right"
        case .bottomLeading: return "Bottom Left"
        case .bottomTrailing: return "Bottom Right"
        case .leftEdge: return "Dock to Left Edge"
        case .rightEdge: return "Dock to Right Edge"
        case .topEdge: return "Dock to Top Edge"
        case .bottomEdge: return "Dock to Bottom Edge"
        }
    }

    var systemImage: String {
        switch self {
        case .nearPointer: return "cursorarrow"
        case .center: return "rectangle.center.inset.filled"
        case .topLeading: return "rectangle.topthird.inset.filled"
        case .topTrailing: return "rectangle.topthird.inset.filled"
        case .bottomLeading: return "rectangle.bottomthird.inset.filled"
        case .bottomTrailing: return "rectangle.bottomthird.inset.filled"
        case .leftEdge: return "rectangle.leadinghalf.inset.filled"
        case .rightEdge: return "rectangle.trailinghalf.inset.filled"
        case .topEdge: return "rectangle.topthird.inset.filled"
        case .bottomEdge: return "rectangle.bottomthird.inset.filled"
        }
    }

    var isDockedEdge: Bool {
        switch self {
        case .leftEdge, .rightEdge, .topEdge, .bottomEdge: return true
        default: return false
        }
    }
}

enum DropActivationMode: String, CaseIterable, Identifiable {
    case shakeWhileDragging
    case onFileDrag
    case manualOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .shakeWhileDragging: return "Shake While Dragging"
        case .onFileDrag: return "Automatically on File Drag"
        case .manualOnly: return "Manual Only"
        }
    }

    var subtitle: String {
        switch self {
        case .shakeWhileDragging:
            return "Wiggle the pointer back and forth while dragging files to summon the drop area."
        case .onFileDrag:
            return "Show the drop area automatically as soon as you start dragging files, images, or links."
        case .manualOnly:
            return "Only open the drop area using your keyboard shortcut or the menu bar icon."
        }
    }

    var systemImage: String {
        switch self {
        case .shakeWhileDragging: return "hand.draw"
        case .onFileDrag: return "arrow.down.doc"
        case .manualOnly: return "command"
        }
    }
}

enum PanelVisibilityMode: String, CaseIterable, Identifiable {
    case untilDraggedOut
    case keepAfterDragOut
    case alwaysVisible

    var id: String { rawValue }

    var title: String {
        switch self {
        case .untilDraggedOut: return "Until Files Are Dragged Out"
        case .keepAfterDragOut: return "Keep Files After Dragging Out"
        case .alwaysVisible: return "Always Visible"
        }
    }

    var subtitle: String {
        switch self {
        case .untilDraggedOut:
            return "Hides when unfocused and empty. Once files are dropped, stays visible across apps until you drag them out to another place."
        case .keepAfterDragOut:
            return "Hides when unfocused and empty, stays visible while holding files, and keeps files on the shelf after dragging them out."
        case .alwaysVisible:
            return "Keep the floating drop area visible above other windows until you manually close it."
        }
    }

    var systemImage: String {
        switch self {
        case .untilDraggedOut: return "arrow.up.right.square"
        case .keepAfterDragOut: return "tray.full"
        case .alwaysVisible: return "pin"
        }
    }
}

enum ExpandedViewMode: String, CaseIterable, Identifiable {
    case grid
    case list

    var id: String { rawValue }
}

enum ThailaPreferences {
    static let showOnLaunchKey = "showShelfOnLaunch"
    static let shakeToShowKey = "shakeToShowShelf"
    static let dropActivationModeKey = "dropActivationMode"
    static let panelVisibilityModeKey = "panelVisibilityMode"
    static let clearFilesOnCloseKey = "clearFilesOnClose"
    static let expandedViewModeKey = "expandedViewMode"
    static let hasCompletedOnboardingKey = "hasCompletedOnboarding"
    static let dataDirectoryPathKey = "dataDirectoryPath"
    static let panelPositionKey = "panelPosition"
    static let panelScreenIDKey = "panelScreenID"
    static let automaticallyCheckForUpdatesKey = "automaticallyCheckForUpdates"
    static let lastUpdateCheckDateKey = "lastUpdateCheckDate"
    static let hotKeyDisplay = "⌃⌥⌘Space"

    static var showShelfOnLaunch: Bool {
        get {
            if UserDefaults.standard.object(forKey: showOnLaunchKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: showOnLaunchKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: showOnLaunchKey)
        }
    }

    static var dropActivationMode: DropActivationMode {
        get {
            if let raw = UserDefaults.standard.string(forKey: dropActivationModeKey),
               let mode = DropActivationMode(rawValue: raw) {
                return mode
            }
            // Migrate legacy shakeToShowShelf boolean if present.
            if UserDefaults.standard.object(forKey: shakeToShowKey) != nil {
                return UserDefaults.standard.bool(forKey: shakeToShowKey) ? .shakeWhileDragging : .manualOnly
            }
            return .shakeWhileDragging
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: dropActivationModeKey)
            UserDefaults.standard.set(newValue != .manualOnly, forKey: shakeToShowKey)
        }
    }

    static var panelVisibilityMode: PanelVisibilityMode {
        get {
            guard let raw = UserDefaults.standard.string(forKey: panelVisibilityModeKey) else {
                return .untilDraggedOut
            }
            if let mode = PanelVisibilityMode(rawValue: raw) {
                return mode
            }
            // Migrate earlier focus-based modes to the improved drag-out lifecycle.
            if raw == "whileFocused" || raw == "whileFocusedOrPopulated" {
                return .untilDraggedOut
            }
            return .untilDraggedOut
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: panelVisibilityModeKey)
        }
    }

    static var clearFilesOnClose: Bool {
        get { UserDefaults.standard.bool(forKey: clearFilesOnCloseKey) }
        set { UserDefaults.standard.set(newValue, forKey: clearFilesOnCloseKey) }
    }

    static var expandedViewMode: ExpandedViewMode {
        get {
            guard let raw = UserDefaults.standard.string(forKey: expandedViewModeKey),
                  let mode = ExpandedViewMode(rawValue: raw) else {
                return .grid
            }
            return mode
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: expandedViewModeKey)
        }
    }

    static var hasCompletedOnboarding: Bool {
        get { UserDefaults.standard.bool(forKey: hasCompletedOnboardingKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasCompletedOnboardingKey) }
    }

    static var customDataDirectoryURL: URL? {
        get {
            guard let path = UserDefaults.standard.string(forKey: dataDirectoryPathKey),
                  !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        set {
            if let url = newValue {
                UserDefaults.standard.set(url.standardizedFileURL.path, forKey: dataDirectoryPathKey)
            } else {
                UserDefaults.standard.removeObject(forKey: dataDirectoryPathKey)
            }
        }
    }

    static var shakeToShowShelf: Bool {
        get { dropActivationMode == .shakeWhileDragging }
        set { dropActivationMode = newValue ? .shakeWhileDragging : .manualOnly }
    }

    static var panelPosition: PanelPosition {
        get {
            guard let raw = UserDefaults.standard.string(forKey: panelPositionKey),
                  let position = PanelPosition(rawValue: raw) else { return .nearPointer }
            return position
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: panelPositionKey)
        }
    }

    static var panelScreenID: String? {
        get { UserDefaults.standard.string(forKey: panelScreenIDKey) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: panelScreenIDKey)
            } else {
                UserDefaults.standard.removeObject(forKey: panelScreenIDKey)
            }
        }
    }

    static var automaticallyCheckForUpdates: Bool {
        get {
            if UserDefaults.standard.object(forKey: automaticallyCheckForUpdatesKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: automaticallyCheckForUpdatesKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: automaticallyCheckForUpdatesKey)
        }
    }

    static var lastUpdateCheckDate: Date? {
        get { UserDefaults.standard.object(forKey: lastUpdateCheckDateKey) as? Date }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: lastUpdateCheckDateKey)
            } else {
                UserDefaults.standard.removeObject(forKey: lastUpdateCheckDateKey)
            }
        }
    }
}

extension NSScreen {
    var thailaScreenID: String? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.stringValue
    }
}
