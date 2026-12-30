import AppKit
import SwiftUI

struct ShelfPanelView: View {
    @ObservedObject var store: ShelfStore
    var onClose: () -> Void
    var onQuickLook: ([URL]) -> Void
    var onDockToEdge: () -> Void
    var onCustomize: () -> Void
    var onSettings: () -> Void
    var onShowActionMenu: () -> Void
    var onShowSortMenu: () -> Void = {}
    var onDragOutBegan: () -> Void = {}
    var onDragOutCompleted: ([ShelfItem], Bool) -> Void = { _, _ in }

    @Namespace private var glassNamespace

    private let panelCornerRadius = ShelfDropContainerView.cornerRadius

    private var isExpandedMode: Bool {
        store.isCollectionExpanded && store.activeShelf.items.count > 1
    }

    var body: some View {
        let isEmpty = store.activeShelf.items.isEmpty
        GlassEffectContainer(spacing: 14) {
            ZStack {
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.24),
                        Color.black.opacity(0.46),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .clipShape(RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous))
                .allowsHitTesting(false)

                // Explicit background drag handle: dragging empty space moves
                // the floating box; file tiles and buttons sit above this layer.
                WindowDragHandle {
                    if !store.selectedItemIDs.isEmpty {
                        store.clearSelection()
                    }
                }

                if isExpandedMode {
                    expandedPanel
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else {
                    compactContentArea
                        .padding(.top, isEmpty ? 0 : 40)
                        .padding(.bottom, isEmpty ? 0 : 42)
                        .padding(.horizontal, isEmpty ? 0 : 10)

                    topControls
                    tickerOverlay
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .focusEffectDisabled()
        .overlay {
            RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
                .allowsHitTesting(false)
        }
        .overlay {
            if store.isDropTargeted {
                RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.85), lineWidth: 2)
                    .background(
                        RoundedRectangle(cornerRadius: panelCornerRadius, style: .continuous)
                            .fill(Color.accentColor.opacity(0.08))
                    )
                    .padding(1)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.28), value: store.activeShelf.items)
        .animation(.snappy(duration: 0.24), value: store.isCollectionExpanded)
        .animation(.easeInOut(duration: 0.14), value: store.isDropTargeted)
        .animation(.easeInOut(duration: 0.16), value: store.isPanelHovered)
    }

    // MARK: - Expanded mode (landscape reference layout)

    private var expandedPanel: some View {
        VStack(spacing: 0) {
            expandedHeader
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)

            expandedBody
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var expandedHeader: some View {
        HStack(spacing: 10) {
            expandedCircleButton(systemName: "chevron.left", help: "Back to Compact View") {
                store.collapseCollection()
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(expandedHeaderTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(expandedHeaderSubtitle)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .allowsHitTesting(false)

            Spacer(minLength: 8)

            expandedCircleButton(systemName: "slider.horizontal.3", help: "Actions") {
                onShowActionMenu()
            }

            expandedCircleButton(systemName: "arrow.up.arrow.down", help: "Sort By") {
                onShowSortMenu()
            }

            viewModeToggle
        }
    }

    private func expandedCircleButton(systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.9))
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.11))
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private var viewModeToggle: some View {
        HStack(spacing: 0) {
            viewModeSegment(mode: .grid, systemName: "square.grid.2x2", help: "Grid View")
            viewModeSegment(mode: .list, systemName: "list.bullet", help: "List View")
        }
        .padding(2)
        .background(
            Capsule()
                .fill(Color.white.opacity(0.10))
        )
        .overlay(
            Capsule()
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
        )
    }

    private func viewModeSegment(mode: ExpandedViewMode, systemName: String, help: String) -> some View {
        let isActive = store.expandedViewMode == mode
        return Button {
            withAnimation(.snappy(duration: 0.18)) {
                store.expandedViewMode = mode
            }
        } label: {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(isActive ? 1.0 : 0.65))
                .frame(width: 26, height: 24)
                .background(
                    Capsule()
                        .fill(isActive ? Color.white.opacity(0.20) : Color.clear)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private var expandedBody: some View {
        let items = store.activeShelf.items
        let hasLocalFiles = !store.actionItems.compactMap(\.localFileURL).isEmpty

        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if store.expandedViewMode == .grid {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8),
                            GridItem(.flexible(), spacing: 8),
                        ],
                        spacing: 10
                    ) {
                        ForEach(items) { item in
                            ShelfItemTile(
                                store: store,
                                item: item,
                                style: .grid,
                                onQuickLook: onQuickLook,
                                onDragOutBegan: onDragOutBegan,
                                onDragOutCompleted: onDragOutCompleted
                            )
                        }
                    }
                } else {
                    LazyVStack(spacing: 4) {
                        ForEach(items) { item in
                            ShelfExpandedListRow(
                                store: store,
                                item: item,
                                onQuickLook: onQuickLook,
                                onDragOutBegan: onDragOutBegan,
                                onDragOutCompleted: onDragOutCompleted
                            )
                        }
                    }
                }

                if hasLocalFiles {
                    revealInFinderQuickAction
                        .padding(.leading, 18)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, minHeight: 236, alignment: .topLeading)
            .background(
                WindowDragHandle {
                    if !store.selectedItemIDs.isEmpty {
                        store.clearSelection()
                    }
                }
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var revealInFinderQuickAction: some View {
        Button {
            ShelfActionService.shared.showInFinder(store.actionItems)
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    Circle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 44, height: 44)
                    Circle()
                        .strokeBorder(Color.white.opacity(0.55), lineWidth: 1.5)
                        .frame(width: 44, height: 44)
                    Image(systemName: "arrowshape.turn.up.right.fill")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                Text("Reveal in Finder")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.88))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Reveal selected files in Finder")
    }

    private var expandedHeaderTitle: String {
        let items = store.activeShelf.items
        let groups = store.groups
        if groups.count == 1 {
            return groups[0].tickerTitle
        }
        return "\(items.count) Files"
    }

    private var expandedHeaderSubtitle: String {
        let selected = store.selectedItems
        if !selected.isEmpty {
            let label = itemCountLabel(for: selected)
            let bytes = ShelfMetadataCache.shared.totalBytes(for: selected)
            if bytes > 0 {
                return "Selected: \(label) · \(ShelfByteFormatter.string(fromByteCount: bytes))"
            }
            return "Selected: \(label)"
        }
        let all = store.activeShelf.items
        let bytes = ShelfMetadataCache.shared.totalBytes(for: all)
        if bytes > 0 {
            return "\(all.count) items · \(ShelfByteFormatter.string(fromByteCount: bytes))"
        }
        return "\(all.count) items"
    }

    private func itemCountLabel(for items: [ShelfItem]) -> String {
        let kinds = Set(items.map(\.groupKind))
        if kinds.count == 1, let kind = kinds.first {
            if items.count == 1 {
                return "1 \(kind.singularName)"
            }
            return "\(items.count) \(kind.displayName)"
        }
        return items.count == 1 ? "1 File" : "\(items.count) Files"
    }

    // MARK: - Compact top controls

    private var topControls: some View {
        let hasItems = !store.activeShelf.items.isEmpty
        let showClose = hasItems || store.isPanelHovered
        return VStack {
            HStack(alignment: .top) {
                GlassIconButton(systemName: "xmark", help: "Close Thaila") {
                    onClose()
                }
                .glassEffectID("closeButton", in: glassNamespace)
                .opacity(showClose ? 1 : 0)
                .allowsHitTesting(showClose)
                Spacer()
                if hasItems {
                    actionMenuButton
                        .glassEffectID("actionMenuButton", in: glassNamespace)
                }
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
    }

    private var actionMenuButton: some View {
        GlassIconButton(systemName: "chevron.down", help: "Actions", action: onShowActionMenu)
    }

    // MARK: - Compact content

    @ViewBuilder
    private var compactContentArea: some View {
        let items = store.activeShelf.items
        if items.isEmpty {
            ShelfEmptyView(isDropTargeted: store.isDropTargeted)
                .allowsHitTesting(false)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else if items.count == 1 {
            ShelfItemTile(
                store: store,
                item: items[0],
                style: .hero,
                onQuickLook: onQuickLook,
                onDragOutBegan: onDragOutBegan,
                onDragOutCompleted: onDragOutCompleted
            )
            .transition(.opacity.combined(with: .scale(scale: 0.94)))
        } else {
            groupOverview
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    private var groupOverview: some View {
        let groups = store.groups
        return Group {
            if groups.count == 1 {
                ShelfGroupPreviewTile(
                    group: groups[0],
                    onOpen: { store.selectGroup(groups[0].kind) },
                    onDragOutBegan: onDragOutBegan,
                    onDragOutCompleted: onDragOutCompleted
                )
                .frame(maxWidth: 164)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 146), spacing: 12)],
                        spacing: 12
                    ) {
                        ForEach(groups) { group in
                            ShelfGroupPreviewTile(
                                group: group,
                                onOpen: { store.selectGroup(group.kind) },
                                onDragOutBegan: onDragOutBegan,
                                onDragOutCompleted: onDragOutCompleted
                            )
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)
                    .background(WindowDragHandle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Ticker

    private var tickerOverlay: some View {
        VStack {
            Spacer()
            if !store.activeShelf.items.isEmpty {
                tickerView
                    .padding(.bottom, 12)
                    .padding(.horizontal, 14)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
    }

    @ViewBuilder
    private var tickerView: some View {
        let isExpandable = store.activeShelf.items.count > 1
        let pillContent = HStack(spacing: 5) {
            Text(tickerText)
                .font(.system(size: 11.5, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .contentTransition(.interpolate)

            if isExpandable {
                Image(systemName: store.isCollectionExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .frame(width: 14, height: 14)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)

        if isExpandable {
            Button {
                store.toggleCollectionExpansion()
            } label: {
                pillContent
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID("ticker", in: glassNamespace)
            .animation(.snappy(duration: 0.22), value: tickerText)
            .help(store.isCollectionExpanded ? "Collapse Collection" : "Expand Collection")
            .accessibilityLabel("\(tickerText). \(store.isCollectionExpanded ? "Collapse Collection" : "Expand Collection")")
        } else {
            pillContent
                .glassEffect(.regular, in: .capsule)
                .glassEffectID("ticker", in: glassNamespace)
                .animation(.snappy(duration: 0.22), value: tickerText)
                .accessibilityElement(children: .combine)
        }
    }

    private var tickerText: String {
        let items = store.activeShelf.items
        if items.isEmpty { return "" }
        if !store.selectedItemIDs.isEmpty {
            let selected = store.selectedItems
            if selected.count == 1 {
                return selected[0].title
            }
            return "\(selected.count) of \(items.count) selected"
        }
        if items.count == 1 {
            return items[0].title
        }
        let groups = store.groups
        if groups.count == 1 {
            return groups[0].tickerTitle
        }
        if store.isCollectionExpanded {
            return "\(items.count) files"
        }
        return "\(items.count) files · \(groups.count) groups"
    }
}
