import SwiftUI

struct ShelfEmptyView: View {
    let isDropTargeted: Bool

    var body: some View {
        Text("Drop files here")
            .font(.system(size: 14, weight: .regular))
            .foregroundStyle(isDropTargeted ? Color.white.opacity(0.9) : Color.white.opacity(0.40))
            .scaleEffect(isDropTargeted ? 1.03 : 1.0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.easeInOut(duration: 0.15), value: isDropTargeted)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Drop files here")
    }
}
