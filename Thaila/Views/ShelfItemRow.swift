import SwiftUI

struct ShelfItemRow: View {
    @ObservedObject var store: ShelfStore
    let item: ShelfItem
    var onQuickLook: ([URL]) -> Void

    @State private var isHovered = false

    private var isSelected: Bool {
        store.selectedItemIDs.contains(item.id)
    }

    private var showsActions: Bool {
        isHovered || isSelected
    }

    private var buttonCount: Int {
        (item.canQuickLook ? 1 : 0) + (item.openURL != nil ? 1 : 0) + 1
    }

    private var actionAreaWidth: CGFloat {
        CGFloat(buttonCount) * 24 + CGFloat(max(0, buttonCount - 1)) * 10 + 10
    }

    var body: some View {
        rowContent
            .allowsHitTesting(false)
            .overlay(
                RowInteraction(
                    actionAreaWidth: actionAreaWidth,
                    canQuickLook: item.canQuickLook,
                    canReveal: item.openURL != nil,
                    isRowSelected: { store.selectedItemIDs.contains(item.id) },
                    selectionCount: { store.selectedItemIDs.count },
                    onHoverChange: { isHovered = $0 },
                    onModifierSelect: { flags in
                        store.handleSelectionClick(on: item.id, modifiers: flags)
                    },
                    onPlainSelect: { store.selectOnly(item.id) },
                    onOpen: { item.open() },
                    onQuickLook: {
                        if let url = item.openURL {
                            onQuickLook([url])
                        }
                    },
                    onReveal: { item.revealInFinder() },
                    onRemove: { store.remove(item.id) },
                    onContextOpen: { store.openSelected() },
                    onContextQuickLook: {
                        let urls = store.selectedQuickLookURLs
                        if !urls.isEmpty {
                            onQuickLook(urls)
                        }
                    },
                    onContextCopy: { store.copySelectedToPasteboard() },
                    onContextReveal: { store.revealSelectedInFinder() },
                    onContextRemove: { store.removeSelected() },
                    onDragItems: {
                        let selected = store.selectedItems
                        if store.selectedItemIDs.contains(item.id), !selected.isEmpty {
                            return selected
                        }
                        return [item]
                    }
                )
            )
            .animation(.easeOut(duration: 0.12), value: isSelected)
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }

    private var rowContent: some View {
        HStack(spacing: 11) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(item.subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            if showsActions {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        if item.canQuickLook {
                            RowActionVisual(systemName: "eye")
                        }
                        if item.openURL != nil {
                            RowActionVisual(systemName: "folder")
                        }
                        RowActionVisual(systemName: "xmark")
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(backgroundColor)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(borderColor, lineWidth: 1)
        )
    }

    private var backgroundColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.22)
        }
        return Color.primary.opacity(isHovered ? 0.09 : 0.04)
    }

    private var borderColor: Color {
        isSelected ? Color.accentColor.opacity(0.5) : Color.primary.opacity(0.06)
    }
}
