import AppKit
import Combine
import SwiftUI

final class ShortcutRecorder: ObservableObject {
    static weak var activeRecorder: ShortcutRecorder?

    @Published var action: ThailaShortcutAction?
    private var monitor: Any?
    private var onCapture: ((ThailaShortcut) -> Void)?
    private var onCancel: (() -> Void)?

    func start(
        for action: ThailaShortcutAction,
        onCapture: @escaping (ThailaShortcut) -> Void,
        onCancel: @escaping () -> Void
    ) {
        stop()
        self.action = action
        self.onCapture = onCapture
        self.onCancel = onCancel
        Self.activeRecorder = self
        NotificationCenter.default.post(name: .thailaHotKeysShouldSuspend, object: nil)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.handleKeyEvent(event) ? nil : event
        }
    }

    /// Captures a key event when recording is active. Returns true if consumed.
    func handleKeyEvent(_ event: NSEvent) -> Bool {
        guard action != nil else { return false }
        if event.isARepeat {
            return true
        }
        if event.keyCode == 53 { // Escape cancels recording
            cancel()
            return true
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let modifiers = ShortcutModifiers(eventFlags: flags)
        let shortcut = ThailaShortcut(keyCode: event.keyCode, modifiers: modifiers)
        capture(shortcut)
        return true
    }

    func stop() {
        let wasRecording = action != nil || monitor != nil
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if Self.activeRecorder === self {
            Self.activeRecorder = nil
        }
        action = nil
        if wasRecording {
            NotificationCenter.default.post(name: .thailaHotKeysShouldResume, object: nil)
        }
    }

    private func capture(_ shortcut: ThailaShortcut) {
        let callback = onCapture
        stop()
        callback?(shortcut)
    }

    private func cancel() {
        let callback = onCancel
        stop()
        callback?()
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            NotificationCenter.default.post(name: .thailaHotKeysShouldResume, object: nil)
        }
    }
}

private struct ShortcutConflict: Identifiable {
    let id = UUID()
    let action: ThailaShortcutAction
    let shortcut: ThailaShortcut
    let conflictingAction: ThailaShortcutAction
}

struct ShortcutEditorView: View {
    @ObservedObject var shortcutStore: ShortcutStore
    @StateObject private var recorder = ShortcutRecorder()
    @State private var validationMessage: String?
    @State private var pendingConflict: ShortcutConflict?

    var body: some View {
        Form {
            if let validationMessage {
                Section {
                    Label(validationMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.callout)
                }
            }

            Section {
                ForEach(ThailaShortcutAction.allCases) { action in
                    shortcutRow(action)
                }
            } header: {
                Text("Global Shortcuts")
            } footer: {
                Text("Click Edit, then press the new key combination. Shortcuts work while Thaila is in the background and are saved immediately. Press Escape to cancel recording.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section {
                Button("Reset All to Defaults") {
                    recorder.stop()
                    validationMessage = nil
                    pendingConflict = nil
                    shortcutStore.resetAll()
                }
                .disabled(!shortcutStore.hasCustomizations)
            } footer: {
                Text("Defaults use ⌃⌥⌘ with A (Activate), O (Open), Space (Show/Hide), E (Expand), V (Add from Clipboard) and , (Settings).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .alert(item: $pendingConflict) { conflict in
            Alert(
                title: Text("Shortcut Already in Use"),
                message: Text("“\(conflict.shortcut.displayString)” is already assigned to “\(conflict.conflictingAction.title)”. Replace it? The other shortcut will be left unassigned so you can reassign it."),
                primaryButton: .default(Text("Replace")) {
                    shortcutStore.assign(conflict.shortcut, to: conflict.action, replaceConflicts: true)
                    validationMessage = nil
                },
                secondaryButton: .cancel()
            )
        }
        .onDisappear {
            recorder.stop()
        }
    }

    @ViewBuilder
    private func shortcutRow(_ action: ThailaShortcutAction) -> some View {
        let isRecording = recorder.action == action
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text(action.title)
                        .font(.system(size: 13, weight: .medium))
                    Text(action.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 12)

                if isRecording {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Press keys…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else if let shortcut = shortcutStore.shortcut(for: action) {
                    Text(shortcut.displayString)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    Text("Not Set")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }

                Button(isRecording ? "Cancel" : "Edit") {
                    if isRecording {
                        recorder.stop()
                    } else {
                        startRecording(action)
                    }
                }
                .controlSize(.small)
                .frame(minWidth: 52)

                Button("Reset") {
                    if isRecording {
                        recorder.stop()
                    }
                    validationMessage = nil
                    let defaultShortcut = action.defaultShortcut
                    if let conflict = shortcutStore.conflictingAction(for: defaultShortcut, excluding: action) {
                        pendingConflict = ShortcutConflict(action: action, shortcut: defaultShortcut, conflictingAction: conflict)
                    } else {
                        shortcutStore.reset(action)
                    }
                }
                .controlSize(.small)
                .disabled(shortcutStore.isDefault(action))
            }

            if let status = shortcutStore.registrationErrors[action] {
                Label("Could not register this shortcut (error \(status)). It may be reserved by macOS or already in use by another app.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.leading, 34)
            }
        }
        .padding(.vertical, 2)
    }

    private func startRecording(_ action: ThailaShortcutAction) {
        validationMessage = nil
        pendingConflict = nil
        recorder.start(
            for: action,
            onCapture: { shortcut in
                handleCaptured(shortcut, for: action)
            },
            onCancel: {
                validationMessage = nil
            }
        )
    }

    private func handleCaptured(_ shortcut: ThailaShortcut, for action: ThailaShortcutAction) {
        if let problem = ShortcutValidator.validate(shortcut) {
            validationMessage = problem
            return
        }
        if let conflict = shortcutStore.conflictingAction(for: shortcut, excluding: action) {
            pendingConflict = ShortcutConflict(action: action, shortcut: shortcut, conflictingAction: conflict)
            return
        }
        shortcutStore.assign(shortcut, to: action)
        validationMessage = nil
    }
}
