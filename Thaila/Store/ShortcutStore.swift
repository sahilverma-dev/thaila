import AppKit
import Carbon.HIToolbox
import Combine
import Foundation

struct ShortcutModifiers: OptionSet, Hashable, Codable {
    let rawValue: UInt

    static let control = ShortcutModifiers(rawValue: 1 << 0)
    static let option = ShortcutModifiers(rawValue: 1 << 1)
    static let shift = ShortcutModifiers(rawValue: 1 << 2)
    static let command = ShortcutModifiers(rawValue: 1 << 3)

    init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    init(eventFlags: NSEvent.ModifierFlags) {
        var value: UInt = 0
        if eventFlags.contains(.control) { value |= Self.control.rawValue }
        if eventFlags.contains(.option) { value |= Self.option.rawValue }
        if eventFlags.contains(.shift) { value |= Self.shift.rawValue }
        if eventFlags.contains(.command) { value |= Self.command.rawValue }
        self.init(rawValue: value)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(UInt.self))
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var eventFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if contains(.control) { flags.insert(.control) }
        if contains(.option) { flags.insert(.option) }
        if contains(.shift) { flags.insert(.shift) }
        if contains(.command) { flags.insert(.command) }
        return flags
    }

    var carbonFlags: UInt32 {
        var flags: UInt32 = 0
        if contains(.control) { flags |= UInt32(controlKey) }
        if contains(.option) { flags |= UInt32(optionKey) }
        if contains(.shift) { flags |= UInt32(shiftKey) }
        if contains(.command) { flags |= UInt32(cmdKey) }
        return flags
    }

    var symbolString: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }

    var hasPrimaryModifier: Bool {
        !intersection([.control, .option, .command]).isEmpty
    }
}

struct ThailaShortcut: Codable, Hashable {
    var keyCode: UInt16
    var modifiers: ShortcutModifiers

    var displayString: String {
        modifiers.symbolString + ShortcutKeyNames.name(for: keyCode)
    }
}

enum ShortcutKeyNames {
    static func name(for keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case 0: return "A"
        case 1: return "S"
        case 2: return "D"
        case 3: return "F"
        case 4: return "H"
        case 5: return "G"
        case 6: return "Z"
        case 7: return "X"
        case 8: return "C"
        case 9: return "V"
        case 11: return "B"
        case 12: return "Q"
        case 13: return "W"
        case 14: return "E"
        case 15: return "R"
        case 16: return "Y"
        case 17: return "T"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 22: return "6"
        case 23: return "5"
        case 24: return "="
        case 25: return "9"
        case 26: return "7"
        case 27: return "−"
        case 28: return "8"
        case 29: return "0"
        case 30: return "]"
        case 31: return "O"
        case 32: return "U"
        case 33: return "["
        case 34: return "I"
        case 35: return "P"
        case 36: return "Return"
        case 37: return "L"
        case 38: return "J"
        case 39: return "'"
        case 40: return "K"
        case 41: return ";"
        case 42: return "\\"
        case 43: return ","
        case 44: return "/"
        case 45: return "N"
        case 46: return "M"
        case 47: return "."
        case 48: return "Tab"
        case 49: return "Space"
        case 50: return "`"
        case 51: return "Delete"
        case 53: return "Escape"
        case 65: return "Keypad ."
        case 67: return "Keypad *"
        case 69: return "Keypad +"
        case 71: return "Clear"
        case 75: return "Keypad /"
        case 76: return "Enter"
        case 78: return "Keypad −"
        case 81: return "Keypad ="
        case 82: return "Keypad 0"
        case 83: return "Keypad 1"
        case 84: return "Keypad 2"
        case 85: return "Keypad 3"
        case 86: return "Keypad 4"
        case 87: return "Keypad 5"
        case 88: return "Keypad 6"
        case 89: return "Keypad 7"
        case 91: return "Keypad 8"
        case 92: return "Keypad 9"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 99: return "F3"
        case 100: return "F8"
        case 101: return "F9"
        case 103: return "F11"
        case 105: return "F13"
        case 107: return "F14"
        case 109: return "F10"
        case 111: return "F12"
        case 113: return "F15"
        case 114: return "Help"
        case 115: return "Home"
        case 116: return "Page Up"
        case 117: return "Forward Delete"
        case 118: return "F4"
        case 119: return "End"
        case 120: return "F2"
        case 121: return "Page Down"
        case 122: return "F1"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default: return "Key \(keyCode)"
        }
    }

    static func isSupportedKey(_ keyCode: UInt16) -> Bool {
        !name(for: keyCode).hasPrefix("Key ")
    }

    static func isFunctionKey(_ keyCode: UInt16) -> Bool {
        switch Int(keyCode) {
        case 96, 97, 98, 99, 100, 101, 103, 105, 107, 109, 111, 113, 118, 120, 122:
            return true
        default:
            return false
        }
    }
}

enum ThailaShortcutAction: String, CaseIterable, Identifiable, Codable {
    case activate
    case openOrReveal
    case showOrHide
    case expandCollection
    case addFromClipboard
    case openSettings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .activate: return "Activate Thaila"
        case .openOrReveal: return "Open or Reveal Thaila"
        case .showOrHide: return "Show or Hide Thaila"
        case .expandCollection: return "Expand Current File Collection"
        case .addFromClipboard: return "Add Files from Clipboard"
        case .openSettings: return "Open Thaila Settings"
        }
    }

    var subtitle: String {
        switch self {
        case .activate: return "Bring the floating shelf forward and focus it"
        case .openOrReveal: return "Show the shelf at its configured screen position"
        case .showOrHide: return "Toggle the floating shelf on or off"
        case .expandCollection: return "Expand the grouped file preview into the full grid"
        case .addFromClipboard: return "Import files, links, text or images from the clipboard"
        case .openSettings: return "Open the Thaila settings window"
        }
    }

    var systemImage: String {
        switch self {
        case .activate: return "sparkles"
        case .openOrReveal: return "macwindow"
        case .showOrHide: return "eye"
        case .expandCollection: return "square.grid.2x2"
        case .addFromClipboard: return "doc.on.clipboard"
        case .openSettings: return "gearshape"
        }
    }

    var carbonID: UInt32 {
        switch self {
        case .activate: return 1
        case .openOrReveal: return 2
        case .showOrHide: return 3
        case .expandCollection: return 4
        case .addFromClipboard: return 5
        case .openSettings: return 6
        }
    }

    init?(carbonID: UInt32) {
        guard let match = Self.allCases.first(where: { $0.carbonID == carbonID }) else { return nil }
        self = match
    }

    var defaultShortcut: ThailaShortcut {
        switch self {
        case .activate:
            return ThailaShortcut(keyCode: 0, modifiers: [.control, .option, .command]) // ⌃⌥⌘A
        case .openOrReveal:
            return ThailaShortcut(keyCode: 31, modifiers: [.control, .option, .command]) // ⌃⌥⌘O
        case .showOrHide:
            return ThailaShortcut(keyCode: 49, modifiers: [.control, .option, .command]) // ⌃⌥⌘Space
        case .expandCollection:
            return ThailaShortcut(keyCode: 14, modifiers: [.control, .option, .command]) // ⌃⌥⌘E
        case .addFromClipboard:
            return ThailaShortcut(keyCode: 9, modifiers: [.control, .option, .command]) // ⌃⌥⌘V
        case .openSettings:
            return ThailaShortcut(keyCode: 43, modifiers: [.control, .option, .command]) // ⌃⌥⌘,
        }
    }
}

enum ShortcutValidator {
    static func validate(_ shortcut: ThailaShortcut) -> String? {
        guard ShortcutKeyNames.isSupportedKey(shortcut.keyCode) else {
            return "“\(shortcut.displayString)” isn't supported as a global shortcut."
        }
        if shortcut.modifiers.isEmpty {
            if ShortcutKeyNames.isFunctionKey(shortcut.keyCode) {
                return nil
            }
            return "“\(shortcut.displayString)” needs at least one modifier key (⌘, ⌥ or ⌃)."
        }
        if !shortcut.modifiers.hasPrimaryModifier {
            return "“\(shortcut.displayString)” uses Shift alone, which isn't enough for a global shortcut — add ⌘, ⌥ or ⌃."
        }
        if let reason = reservedReason(for: shortcut) {
            return reason
        }
        return nil
    }

    private static func reservedReason(for shortcut: ThailaShortcut) -> String? {
        let key = Int(shortcut.keyCode)
        let mods = shortcut.modifiers

        if mods == [.command] && key == 49 {
            return "⌘Space is reserved by Spotlight."
        }
        if mods == [.command, .option] && key == 49 {
            return "⌘⌥Space is reserved by Finder search."
        }
        if mods == [.control] && key == 49 {
            return "⌃Space is reserved by macOS input source switching."
        }
        if mods == [.control, .option] && key == 49 {
            return "⌃⌥Space is reserved by macOS input source switching."
        }
        if mods == [.command] && key == 48 {
            return "⌘Tab is reserved for the application switcher."
        }
        if mods == [.command, .shift] && key == 48 {
            return "⇧⌘Tab is reserved for the application switcher."
        }
        if mods == [.command, .option] && key == 53 {
            return "⌘⌥Esc is reserved by Force Quit."
        }
        if mods == [.command, .control] && key == 12 {
            return "⌃⌘Q is reserved for locking the screen."
        }
        if mods == [.command, .shift] && key == 12 {
            return "⇧⌘Q is reserved for logging out."
        }
        if mods == [.command] && key == 12 {
            return "⌘Q is reserved for quitting applications."
        }
        if mods == [.command] && key == 4 {
            return "⌘H is reserved for hiding applications."
        }
        if mods == [.command, .option] && key == 4 {
            return "⌘⌥H is reserved for hiding other applications."
        }
        if mods == [.command] && key == 46 {
            return "⌘M is reserved for minimizing windows."
        }
        if mods == [.command, .shift] && [20, 21, 23].contains(key) {
            return "⇧⌘3/4/5 are reserved by macOS screenshots."
        }
        if mods == [.control] && [123, 124, 125, 126].contains(key) {
            return "Control + arrow keys are reserved by Mission Control and Spaces."
        }
        if mods == [.command, .option] && key == 2 {
            return "⌘⌥D is reserved by the Dock."
        }
        if (mods == [.control] || mods == [.control, .shift]) && key == 48 {
            return "\(shortcut.displayString) is reserved by the system."
        }
        if mods == [.command, .control, .option] && key == 53 {
            return "This shortcut is reserved by the system."
        }
        return nil
    }
}

final class ShortcutStore: ObservableObject {
    @Published private(set) var shortcuts: [ThailaShortcutAction: ThailaShortcut]
    @Published private(set) var unassignedActions: Set<ThailaShortcutAction> = []
    @Published var registrationErrors: [ThailaShortcutAction: OSStatus] = [:]

    private let storageKey = "thaila.shortcuts.v1"

    private struct StoredEntry: Codable {
        let action: String
        let shortcut: ThailaShortcut?
    }

    init() {
        var map: [ThailaShortcutAction: ThailaShortcut] = [:]
        for action in ThailaShortcutAction.allCases {
            map[action] = action.defaultShortcut
        }
        var unassigned: Set<ThailaShortcutAction> = []
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let entries = try? JSONDecoder().decode([StoredEntry].self, from: data) {
            for entry in entries {
                guard let action = ThailaShortcutAction(rawValue: entry.action) else { continue }
                if let shortcut = entry.shortcut {
                    map[action] = shortcut
                } else {
                    map.removeValue(forKey: action)
                    unassigned.insert(action)
                }
            }
        }
        shortcuts = map
        unassignedActions = unassigned
    }

    func shortcut(for action: ThailaShortcutAction) -> ThailaShortcut? {
        shortcuts[action]
    }

    func isUnassigned(_ action: ThailaShortcutAction) -> Bool {
        unassignedActions.contains(action)
    }

    func isDefault(_ action: ThailaShortcutAction) -> Bool {
        !isUnassigned(action) && shortcuts[action] == action.defaultShortcut
    }

    var hasCustomizations: Bool {
        ThailaShortcutAction.allCases.contains { !isDefault($0) }
    }

    /// Returns another action already using this combination, if any.
    func conflictingAction(for shortcut: ThailaShortcut, excluding action: ThailaShortcutAction) -> ThailaShortcutAction? {
        ThailaShortcutAction.allCases.first { candidate in
            candidate != action && shortcuts[candidate] == shortcut
        }
    }

    /// Assigns a shortcut. When `replaceConflicts` is true the conflicting
    /// action is left unassigned instead of keeping a duplicate registration.
    @discardableResult
    func assign(_ shortcut: ThailaShortcut, to action: ThailaShortcutAction, replaceConflicts: Bool = false) -> ThailaShortcutAction? {
        var replaced: ThailaShortcutAction?
        if replaceConflicts, let conflict = conflictingAction(for: shortcut, excluding: action) {
            shortcuts.removeValue(forKey: conflict)
            unassignedActions.insert(conflict)
            replaced = conflict
        }
        shortcuts[action] = shortcut
        unassignedActions.remove(action)
        registrationErrors.removeValue(forKey: action)
        persist()
        return replaced
    }

    func clear(_ action: ThailaShortcutAction) {
        shortcuts.removeValue(forKey: action)
        unassignedActions.insert(action)
        registrationErrors.removeValue(forKey: action)
        persist()
    }

    func reset(_ action: ThailaShortcutAction, replaceConflicts: Bool = true) {
        let defaultShortcut = action.defaultShortcut
        if replaceConflicts, let conflict = conflictingAction(for: defaultShortcut, excluding: action) {
            shortcuts.removeValue(forKey: conflict)
            unassignedActions.insert(conflict)
            registrationErrors.removeValue(forKey: conflict)
        }
        shortcuts[action] = defaultShortcut
        unassignedActions.remove(action)
        registrationErrors.removeValue(forKey: action)
        persist()
    }

    func resetAll() {
        for action in ThailaShortcutAction.allCases {
            shortcuts[action] = action.defaultShortcut
        }
        unassignedActions.removeAll()
        registrationErrors.removeAll()
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    private func persist() {
        let entries = ThailaShortcutAction.allCases.map { action in
            StoredEntry(action: action.rawValue, shortcut: shortcuts[action])
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(entries) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
