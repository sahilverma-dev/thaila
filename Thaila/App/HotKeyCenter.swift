import AppKit
import Carbon.HIToolbox
import Foundation

/// Registers customizable global shortcuts with Carbon's `RegisterEventHotKey`.
/// Carbon hot keys work while Thaila is unfocused and require no Accessibility
/// permission. Each shortcut is registered independently so one conflict does
/// not prevent the others from working.
final class HotKeyCenter {
    var onAction: ((ThailaShortcutAction) -> Void)?

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?
    private let signature: OSType = 0x54484C41 // 'THLA'

    deinit {
        unregisterAll()
        if let handlerRef {
            RemoveEventHandler(handlerRef)
        }
    }

    /// Replaces all registered hot keys with the supplied shortcuts and returns
    /// any combinations macOS refused to register.
    @discardableResult
    func apply(shortcuts: [ThailaShortcutAction: ThailaShortcut]) -> [ThailaShortcutAction: OSStatus] {
        unregisterAll()
        installHandlerIfNeeded()

        var failures: [ThailaShortcutAction: OSStatus] = [:]
        for (action, shortcut) in shortcuts {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: signature, id: action.carbonID)
            let status = RegisterEventHotKey(
                UInt32(shortcut.keyCode),
                shortcut.modifiers.carbonFlags,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                hotKeyRefs[action.carbonID] = ref
            } else {
                failures[action] = status == noErr ? OSStatus(-1) : status
            }
        }
        return failures
    }

    func unregisterAll() {
        for ref in hotKeyRefs.values {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let pointer = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else { return noErr }
                let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, let action = ThailaShortcutAction(carbonID: hotKeyID.id) else {
                    return noErr
                }
                DispatchQueue.main.async {
                    center.onAction?(action)
                }
                return noErr
            },
            1,
            &eventType,
            pointer,
            &handlerRef
        )
    }
}
