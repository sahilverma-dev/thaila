import AppKit

/// Borderless floating shelf panel.
///
/// `isMovableByWindowBackground` is kept `false` so WindowServer never hijacks
/// clicks inside the expanded SwiftUI `ScrollView` to move the whole box.
/// Instead, window movement is triggered explicitly via `performDrag(with:)`
/// from `WindowDragHandleView` (empty background / header space), while file
/// tiles (`RowInteractionView` and `GroupInteractionView`) always drag files out.
final class ThailaPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
