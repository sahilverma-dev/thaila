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
    var onDragOutBegan: () -> Void = {}
    var onDragOutCompleted: ([ShelfItem], Bool) -> Void = { _, _ in }

    @Namespace private var glassNamespace

    private let panelCornerRadius = ShelfDropContainerView.cornerRadius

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

                contentArea
                    .padding(.top, isEmpty ? 0 : 40)
                    .padding(.bottom, isEmpty ? 0 : 42)
                    .padding(.horizontal, isEmpty ? 0 : 10)

                topControls
                tickerOverlay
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

    // MARK: - Top controls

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

    // MARK: - Content

    @ViewBuilder
    private var contentArea: some View {
        let items = store.activeShelf.items
        if items.isEmpty {
            ShelfEmptyView(isDropTargeted: store.isDropTargeted)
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity.combined(with: .scale(scale: 0.94)))
        } else if store.isCollectionExpanded {
            expandedGrid(items)
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        } else {
            groupOverview
                .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    private func expandedGrid(_ items: [ShelfItem]) -> some View {
        ScrollView {
            LazyVGrid(
                columns: [
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
                    GridItem(.flexible(), spacing: 10),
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
            .padding(.horizontal, 4)
            .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                .frame(maxWidth: 240)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
