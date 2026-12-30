import SwiftUI

private struct AsyncPreviewImage: View {
    let item: ShelfItem
    let maxPixel: CGFloat

    @State private var loadedImage: NSImage?

    var body: some View {
        Image(nsImage: displayedImage)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .task(id: taskID) {
                guard item.groupKind == .images, let url = item.localFileURL else {
                    loadedImage = nil
                    return
                }
                if let cached = ShelfThumbnailCache.shared.cachedThumbnail(for: url, maxPixel: maxPixel) {
                    loadedImage = cached
                    return
                }
                ShelfThumbnailCache.shared.loadThumbnail(for: url, maxPixel: maxPixel) { image in
                    loadedImage = image
                }
            }
    }

    private var taskID: String {
        "\(item.id.uuidString)#\(Int(maxPixel))#\(item.localFileURL?.path ?? "")"
    }

    private var displayedImage: NSImage {
        if let loadedImage {
            return loadedImage
        }
        if item.groupKind == .images, let url = item.localFileURL {
            if let cached = ShelfThumbnailCache.shared.cachedThumbnail(for: url, maxPixel: maxPixel) {
                return cached
            }
            if case .file(let path) = item.kind {
                return NSWorkspace.shared.icon(forFile: path)
            }
            return NSImage(systemSymbolName: "photo", accessibilityDescription: "Image") ?? NSImage()
        }
        return item.icon
    }
}

struct AsyncItemMetadataText: View {
    let item: ShelfItem

    @State private var metadata: ShelfItemMetadata?

    var body: some View {
        Text(summaryText)
            .task(id: taskID) {
                if let cached = ShelfMetadataCache.shared.cachedMetadata(for: item) {
                    metadata = cached
                    return
                }
                ShelfMetadataCache.shared.loadMetadata(for: item) { value in
                    metadata = value
                }
            }
    }

    private var taskID: String {
        "\(item.id.uuidString)#\(item.localFileURL?.path ?? "")"
    }

    private var summaryText: String {
        if let resolved = metadata ?? ShelfMetadataCache.shared.cachedMetadata(for: item) {
            return resolved.summary(for: item)
        }
        return item.subtitle
    }
}

struct ShelfItemTile: View {
    enum Style {
        case grid
        case hero
    }

    @ObservedObject var store: ShelfStore
    let item: ShelfItem
    var style: Style = .grid
    var onQuickLook: ([URL]) -> Void
    var onDragOutBegan: () -> Void = {}
    var onDragOutCompleted: ([ShelfItem], Bool) -> Void = { _, _ in }

    @State private var isHovered = false

    private var isSelected: Bool {
        store.selectedItemIDs.contains(item.id)
    }

    var body: some View {
        visual
            .allowsHitTesting(false)
            .overlay(
                RowInteraction(
                    actionAreaWidth: 0,
                    canQuickLook: item.quickLookURL != nil,
                    canReveal: item.localFileURL != nil,
                    isRowSelected: { store.selectedItemIDs.contains(item.id) },
                    selectionCount: { store.selectedItemIDs.count },
                    onHoverChange: { isHovered = $0 },
                    onModifierSelect: { flags in
                        store.handleSelectionClick(on: item.id, modifiers: flags)
                    },
                    onPlainSelect: { store.selectOnly(item.id) },
                    onOpen: { item.open() },
                    onQuickLook: {
                        if let url = item.quickLookURL {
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
                    },
                    onDragOutBegan: onDragOutBegan,
                    onDragOutCompleted: onDragOutCompleted
                )
            )
            .animation(.easeOut(duration: 0.12), value: isSelected)
            .animation(.easeOut(duration: 0.12), value: isHovered)
    }

    @ViewBuilder
    private var visual: some View {
        switch style {
        case .hero:
            AsyncPreviewImage(item: item, maxPixel: 640)
                .frame(maxWidth: 88, maxHeight: 88)
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(backgroundColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(borderColor, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.22), radius: 10, y: 5)

        case .grid:
            VStack(spacing: 8) {
                AsyncPreviewImage(item: item, maxPixel: 360)
                    .frame(maxWidth: 96, maxHeight: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(color: .black.opacity(0.32), radius: 5, y: 2)
                    .frame(height: 60)

                VStack(spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(Color.white.opacity(isSelected ? 1.0 : 0.92))
                        .frame(maxWidth: .infinity)

                    AsyncItemMetadataText(item: item)
                        .font(.system(size: 10.5, weight: .regular))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(Color.white.opacity(isSelected ? 0.88 : 0.48))
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 118)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(gridBackgroundColor)
            )
        }
    }

    private var gridBackgroundColor: Color {
        if isSelected {
            return Color.accentColor
        }
        return isHovered ? Color.white.opacity(0.06) : Color.clear
    }

    private var backgroundColor: Color {
        if isSelected {
            return Color.accentColor.opacity(0.24)
        }
        return Color.primary.opacity(isHovered ? 0.10 : 0.045)
    }

    private var borderColor: Color {
        isSelected ? Color.accentColor.opacity(0.6) : Color.primary.opacity(isHovered ? 0.12 : 0.06)
    }
}

struct ShelfExpandedListRow: View {
    @ObservedObject var store: ShelfStore
    let item: ShelfItem
    var onQuickLook: ([URL]) -> Void
    var onDragOutBegan: () -> Void = {}
    var onDragOutCompleted: ([ShelfItem], Bool) -> Void = { _, _ in }

    @State private var isHovered = false

    private var isSelected: Bool {
        store.selectedItemIDs.contains(item.id)
    }

    var body: some View {
        HStack(spacing: 10) {
            AsyncPreviewImage(item: item, maxPixel: 160)
                .frame(width: 38, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(Color.white.opacity(isSelected ? 1.0 : 0.92))
                AsyncItemMetadataText(item: item)
                    .font(.system(size: 10.5, weight: .regular))
                    .lineLimit(1)
                    .foregroundStyle(Color.white.opacity(isSelected ? 0.88 : 0.48))
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isSelected ? Color.accentColor : (isHovered ? Color.white.opacity(0.06) : Color.clear))
        )
        .allowsHitTesting(false)
        .overlay(
            RowInteraction(
                actionAreaWidth: 0,
                canQuickLook: item.quickLookURL != nil,
                canReveal: item.localFileURL != nil,
                isRowSelected: { store.selectedItemIDs.contains(item.id) },
                selectionCount: { store.selectedItemIDs.count },
                onHoverChange: { isHovered = $0 },
                onModifierSelect: { flags in
                    store.handleSelectionClick(on: item.id, modifiers: flags)
                },
                onPlainSelect: { store.selectOnly(item.id) },
                onOpen: { item.open() },
                onQuickLook: {
                    if let url = item.quickLookURL {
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
                },
                onDragOutBegan: onDragOutBegan,
                onDragOutCompleted: onDragOutCompleted
            )
        )
        .animation(.easeOut(duration: 0.12), value: isSelected)
        .animation(.easeOut(duration: 0.12), value: isHovered)
    }
}

struct ShelfGroupPreviewTile: View {
    let group: ShelfGroup
    let onOpen: () -> Void
    var onDragOutBegan: () -> Void = {}
    var onDragOutCompleted: ([ShelfItem], Bool) -> Void = { _, _ in }

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                ForEach(Array(group.items.prefix(3).enumerated().reversed()), id: \.offset) { entry in
                    let reverseIndex = min(2, group.items.prefix(3).count - 1) - entry.offset
                    let item = entry.element
                    AsyncPreviewImage(item: item, maxPixel: 256)
                        .frame(width: 42, height: 42)
                        .padding(3)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.primary.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                        )
                        .rotationEffect(.degrees(Double(reverseIndex - 1) * 7))
                        .offset(x: CGFloat(reverseIndex - 1) * 12, y: CGFloat(reverseIndex) * 2)
                        .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
                }
            }
            .frame(width: 96, height: 54)

            VStack(spacing: 1) {
                Text(group.kind.displayName)
                    .font(.system(size: 12, weight: .semibold))
                Text(group.tickerTitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 100)
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .allowsHitTesting(false)
        .overlay(
            GroupInteraction(
                tooltip: "Drag out to move all \(group.tickerTitle) · Click to expand",
                onHoverChange: { isHovered = $0 },
                onClick: onOpen,
                onDragItems: { group.items },
                onDragOutBegan: onDragOutBegan,
                onDragOutCompleted: onDragOutCompleted
            )
        )
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
        .scaleEffect(isHovered ? 1.015 : 1.0)
        .animation(.easeOut(duration: 0.14), value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(group.kind.displayName), \(group.tickerTitle). Drag out or click to expand.")
    }
}
