import SwiftUI

private struct AsyncPreviewImage: View {
    let item: ShelfItem
    let maxPixel: CGFloat
    var showsVideoBadge: Bool = true
    var videoBadgeSize: CGFloat = 24

    @State private var loadedImage: NSImage?

    private var resolvedThumbnail: NSImage? {
        if let loadedImage {
            return loadedImage
        }
        guard item.supportsThumbnailPreview, let url = item.localFileURL else {
            return nil
        }
        return ShelfThumbnailCache.shared.cachedThumbnail(for: url, maxPixel: maxPixel)
    }

    var body: some View {
        Image(nsImage: displayedImage)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .overlay {
                if showsVideoBadge, item.groupKind == .videos, resolvedThumbnail != nil {
                    Image(systemName: "play.fill")
                        .font(.system(size: videoBadgeSize * 0.42, weight: .semibold))
                        .foregroundStyle(.white)
                        .offset(x: 0.75)
                        .frame(width: videoBadgeSize, height: videoBadgeSize)
                        .glassEffect(.regular, in: .circle)
                        .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                }
            }
            .task(id: taskID) {
                guard item.supportsThumbnailPreview, let url = item.localFileURL else {
                    loadedImage = nil
                    return
                }
                if let cached = ShelfThumbnailCache.shared.cachedThumbnail(for: url, maxPixel: maxPixel) {
                    loadedImage = cached
                    return
                }
                let image = await ShelfThumbnailCache.shared.loadThumbnail(
                    for: url,
                    kind: item.groupKind,
                    maxPixel: maxPixel
                )
                guard !Task.isCancelled else { return }
                loadedImage = image
            }
    }

    private var taskID: String {
        "\(item.id.uuidString)#\(Int(maxPixel))#\(item.localFileURL?.path ?? "")"
    }

    private var displayedImage: NSImage {
        if let thumbnail = resolvedThumbnail {
            return thumbnail
        }
        if item.supportsThumbnailPreview {
            if case .file(let path) = item.kind {
                return NSWorkspace.shared.icon(forFile: path)
            }
            let symbol = item.groupKind == .videos ? "film" : "photo"
            return NSImage(systemSymbolName: symbol, accessibilityDescription: item.groupKind.singularName) ?? NSImage()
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
            AsyncPreviewImage(item: item, maxPixel: 512, videoBadgeSize: 26)
                .frame(maxWidth: 94, maxHeight: 84)
                .clipShape(RoundedRectangle(cornerRadius: item.supportsThumbnailPreview ? 10 : 4, style: .continuous))
                .overlay {
                    if item.supportsThumbnailPreview {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                    }
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isSelected ? Color.accentColor.opacity(0.26) : (isHovered ? Color.white.opacity(0.06) : Color.clear))
                )
                .shadow(color: .black.opacity(0.32), radius: 8, y: 4)
                .scaleEffect(isHovered ? 1.03 : 1.0)

        case .grid:
            VStack(spacing: 8) {
                AsyncPreviewImage(item: item, maxPixel: 360, videoBadgeSize: 22)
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
}

private struct AsyncListMetadataColumn: View {
    let item: ShelfItem
    let isSelected: Bool

    @State private var metadata: ShelfItemMetadata?

    var body: some View {
        let resolved = metadata ?? ShelfMetadataCache.shared.cachedMetadata(for: item)
        VStack(alignment: .trailing, spacing: 1) {
            Text(resolved?.primaryMeta(for: item) ?? item.subtitle)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(isSelected ? 0.92 : 0.56))
                .lineLimit(1)
            if let secondary = resolved?.secondaryMeta(for: item) {
                Text(secondary)
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(Color.white.opacity(isSelected ? 0.78 : 0.36))
                    .lineLimit(1)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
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
}

struct ShelfExpandedListRow: View {
    @ObservedObject var store: ShelfStore
    let item: ShelfItem
    var roundTopCorners: Bool = true
    var roundBottomCorners: Bool = true
    var onQuickLook: ([URL]) -> Void
    var onDragOutBegan: () -> Void = {}
    var onDragOutCompleted: ([ShelfItem], Bool) -> Void = { _, _ in }

    @State private var isHovered = false

    private var isSelected: Bool {
        store.selectedItemIDs.contains(item.id)
    }

    var body: some View {
        let topRadius: CGFloat = (isSelected && !roundTopCorners) ? 0 : 8
        let bottomRadius: CGFloat = (isSelected && !roundBottomCorners) ? 0 : 8

        HStack(spacing: 10) {
            AsyncPreviewImage(item: item, maxPixel: 96, showsVideoBadge: false)
                .frame(width: item.supportsThumbnailPreview ? 22 : 20, height: item.supportsThumbnailPreview ? 18 : 20)
                .clipShape(RoundedRectangle(cornerRadius: item.supportsThumbnailPreview ? 3 : 2, style: .continuous))
                .frame(width: 24, height: 22)

            Text(item.title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(Color.white.opacity(isSelected ? 1.0 : 0.90))

            Spacer(minLength: 10)

            AsyncListMetadataColumn(item: item, isSelected: isSelected)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: topRadius,
                bottomLeadingRadius: bottomRadius,
                bottomTrailingRadius: bottomRadius,
                topTrailingRadius: topRadius,
                style: .continuous
            )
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

/// Compact fanned stack preview for multi-file shelves (both single-type and
/// mixed-type collections). Picks representative items across groups so every
/// file kind in the shelf is visible in the fan without nested boxes or clipping.
struct ShelfCollectionStackView: View {
    let items: [ShelfItem]
    let groups: [ShelfGroup]
    let onOpen: () -> Void
    var onDragOutBegan: () -> Void = {}
    var onDragOutCompleted: ([ShelfItem], Bool) -> Void = { _, _ in }

    @State private var isHovered = false

    private var previewItems: [ShelfItem] {
        guard items.count > 1 else { return items }
        if groups.count <= 1 {
            return Array(items.prefix(4))
        }
        // Interleave one representative item from each group first so mixed
        // file types (e.g. images + PDFs) all appear in the stack.
        var picked: [ShelfItem] = []
        var usedIDs = Set<UUID>()
        for group in groups {
            if let first = group.items.first, picked.count < 4 {
                picked.append(first)
                usedIDs.insert(first.id)
            }
        }
        for item in items where picked.count < 4 && !usedIDs.contains(item.id) {
            picked.append(item)
            usedIDs.insert(item.id)
        }
        return picked
    }

    var body: some View {
        let stack = previewItems
        let count = stack.count
        ZStack {
            ForEach(Array(stack.enumerated().reversed()), id: \.element.id) { index, item in
                let layout = cardLayout(index: index, count: count)
                stackCard(for: item)
                    .rotationEffect(.degrees(layout.angle * (isHovered ? 1.18 : 1.0)))
                    .offset(
                        x: layout.offsetX * (isHovered ? 1.14 : 1.0),
                        y: layout.offsetY
                    )
                    .scaleEffect(layout.scale)
            }
        }
        .frame(width: 144, height: 100)
        .scaleEffect(isHovered ? 1.03 : 1.0)
        .contentShape(Rectangle())
        .allowsHitTesting(false)
        .overlay(
            GroupInteraction(
                tooltip: "Drag out all \(items.count) files · Click to expand",
                onHoverChange: { isHovered = $0 },
                onClick: onOpen,
                onDragItems: { items },
                onDragOutBegan: onDragOutBegan,
                onDragOutCompleted: onDragOutCompleted
            )
        )
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isHovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(items.count) files. Drag out or click to expand.")
    }

    @ViewBuilder
    private func stackCard(for item: ShelfItem) -> some View {
        if item.supportsThumbnailPreview {
            AsyncPreviewImage(item: item, maxPixel: 256, videoBadgeSize: 20)
                .frame(maxWidth: 80, maxHeight: 68)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75)
                )
                .shadow(color: .black.opacity(0.42), radius: 6, y: 3)
        } else {
            AsyncPreviewImage(item: item, maxPixel: 256, showsVideoBadge: false)
                .frame(width: 64, height: 64)
                .shadow(color: .black.opacity(0.38), radius: 6, y: 3)
        }
    }

    private func cardLayout(index: Int, count: Int) -> (angle: Double, offsetX: CGFloat, offsetY: CGFloat, scale: CGFloat) {
        // Index 0 is the frontmost card; higher indices sit behind it.
        switch count {
        case 2:
            return index == 0
                ? (angle: 2.5, offsetX: 8, offsetY: 2, scale: 1.0)
                : (angle: -8.0, offsetX: -12, offsetY: -3, scale: 0.94)
        case 3:
            switch index {
            case 0: return (angle: 0.0, offsetX: 0, offsetY: 4, scale: 1.0)
            case 1: return (angle: -9.5, offsetX: -16, offsetY: -2, scale: 0.93)
            default: return (angle: 9.0, offsetX: 16, offsetY: -1, scale: 0.93)
            }
        default:
            switch index {
            case 0: return (angle: 0.0, offsetX: 0, offsetY: 5, scale: 1.0)
            case 1: return (angle: -8.5, offsetX: -15, offsetY: 0, scale: 0.94)
            case 2: return (angle: 8.5, offsetX: 15, offsetY: -1, scale: 0.94)
            default: return (angle: -14.0, offsetX: -24, offsetY: -5, scale: 0.88)
            }
        }
    }
}
