import AppKit
import SwiftUI

/// Native translucent circular toolbar button.
struct GlassIconButton: View {
    let systemName: String
    let help: String
    var size: ControlSize = .regular
    let action: () -> Void

    private var iconFontSize: CGFloat {
        size == .large ? 12.5 : 11
    }

    private var iconFrameSize: CGFloat {
        size == .large ? 18 : 14
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: iconFontSize, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .frame(width: iconFrameSize, height: iconFrameSize)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(size)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Visual for the small per-row hover actions. The row's AppKit interaction
/// overlay receives the actual clicks; these are drawn as translucent circular badges.
struct RowActionVisual: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 10, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .frame(width: 24, height: 24)
            .glassEffect(.regular.interactive(), in: .circle)
    }
}

/// Native AppKit `NSSearchField` bridged into SwiftUI.
struct NativeSearchField: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = placeholder
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.controlSize = .regular
        field.font = .systemFont(ofSize: 13)
        field.target = context.coordinator
        field.action = #selector(Coordinator.textChanged(_:))
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ nsView: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if nsView.stringValue != text {
            nsView.stringValue = text
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: NativeSearchField

        init(_ parent: NativeSearchField) {
            self.parent = parent
        }

        @objc func textChanged(_ sender: NSSearchField) {
            if parent.text != sender.stringValue {
                parent.text = sender.stringValue
            }
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            if parent.text != field.stringValue {
                parent.text = field.stringValue
            }
        }
    }
}
