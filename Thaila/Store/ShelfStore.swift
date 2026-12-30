import AppKit
import Combine
import Foundation

final class ShelfStore: ObservableObject {
    @Published private(set) var shelves: [Shelf]
    @Published var activeShelfID: UUID
    @Published var query: String = "" {
        didSet {
            pruneSelectionToVisibleItems()
        }
    }
    @Published var selectedItemIDs: Set<UUID> = []
    @Published var isDropTargeted = false
    @Published var isPanelHovered = false
    @Published var isCollectionExpanded = false
    @Published var expandedViewMode: ExpandedViewMode = ThailaPreferences.expandedViewMode {
        didSet {
            if ThailaPreferences.expandedViewMode != expandedViewMode {
                ThailaPreferences.expandedViewMode = expandedViewMode
            }
        }
    }
    @Published private(set) var activeSortOption: ShelfSortOption?
    @Published private(set) var dataDirectoryURL: URL = AppPaths.supportDirectory

    private var selectionAnchorID: UUID?

    private struct Database: Codable {
        var shelves: [Shelf]
        var activeShelfID: UUID?
    }

    init() {
        var loadedCustomShelves: [Shelf] = []
        var hadLegacyUnmarkedData = false
        if let data = try? Data(contentsOf: AppPaths.databaseURL),
           let database = try? JSONDecoder().decode(Database.self, from: data) {
            loadedCustomShelves = database.shelves.filter(\.isCustomSaved)
            hadLegacyUnmarkedData = database.shelves.contains { !$0.isCustomSaved }
        }
        // Always begin on a fresh temporary drop shelf; only explicitly saved
        // custom shelves are persisted across launches.
        let temporaryShelf = Shelf(name: "Temporary Shelf", isCustomSaved: false)
        shelves = [temporaryShelf] + loadedCustomShelves
        activeShelfID = temporaryShelf.id
        if hadLegacyUnmarkedData {
            persist()
        }
        cleanupOrphanedImages()
    }

    var customShelves: [Shelf] {
        shelves.filter(\.isCustomSaved)
    }

    var isActiveShelfCustomSaved: Bool {
        activeShelf.isCustomSaved
    }

    var activeShelf: Shelf {
        shelves.first(where: { $0.id == activeShelfID }) ?? shelves[0]
    }

    var filteredItems: [ShelfItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return activeShelf.items }
        return activeShelf.items.filter {
            $0.title.localizedCaseInsensitiveContains(needle)
                || $0.subtitle.localizedCaseInsensitiveContains(needle)
        }
    }

    var selectedItems: [ShelfItem] {
        let ids = selectedItemIDs
        return activeShelf.items.filter { ids.contains($0.id) }
    }

    var selectedQuickLookURLs: [URL] {
        selectedItems.compactMap(\.quickLookURL)
    }

    /// Items the contextual action menu should act on: the explicit selection
    /// when there is one, otherwise the whole current shelf.
    var actionItems: [ShelfItem] {
        selectedItems.isEmpty ? activeShelf.items : selectedItems
    }

    /// Current shelf items grouped by file kind for the compact preview.
    var groups: [ShelfGroup] {
        var order: [ShelfGroupKind] = []
        var buckets: [ShelfGroupKind: [ShelfItem]] = [:]
        for item in activeShelf.items {
            let kind = item.groupKind
            if buckets[kind] == nil {
                order.append(kind)
            }
            buckets[kind, default: []].append(item)
        }
        return order.map { ShelfGroup(kind: $0, items: buckets[$0] ?? []) }
    }

    // MARK: - Items

    func add(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        let wasEmpty = activeShelf.items.isEmpty
        clearSelection()
        activeSortOption = nil
        if wasEmpty {
            isCollectionExpanded = false
        }
        mutateActiveShelf { shelf in
            shelf.items.insert(contentsOf: items, at: 0)
        }
    }

    func remove(_ id: UUID) {
        mutateActiveShelf { shelf in
            shelf.items.removeAll { $0.id == id }
        }
        selectedItemIDs.remove(id)
        if selectionAnchorID == id {
            selectionAnchorID = nil
        }
        if activeShelf.items.count <= 1 {
            isCollectionExpanded = false
        }
        cleanupOrphanedImages()
    }

    func removeSelected() {
        guard !selectedItemIDs.isEmpty else { return }
        let ids = selectedItemIDs
        mutateActiveShelf { shelf in
            shelf.items.removeAll { ids.contains($0.id) }
        }
        clearSelection()
        if activeShelf.items.count <= 1 {
            isCollectionExpanded = false
        }
        cleanupOrphanedImages()
    }

    func clearActive() {
        mutateActiveShelf { $0.items.removeAll() }
        clearSelection()
        activeSortOption = nil
        isCollectionExpanded = false
        cleanupOrphanedImages()
    }

    func removeItems(withIDs ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        mutateActiveShelf { shelf in
            shelf.items.removeAll { ids.contains($0.id) }
        }
        selectedItemIDs.subtract(ids)
        if let anchor = selectionAnchorID, ids.contains(anchor) {
            selectionAnchorID = nil
        }
        if activeShelf.items.count <= 1 {
            isCollectionExpanded = false
        }
        cleanupOrphanedImages()
    }

    func updateFilePath(for id: UUID, to newURL: URL) {
        guard let shelfIndex = shelves.firstIndex(where: { $0.id == activeShelfID }),
              let itemIndex = shelves[shelfIndex].items.firstIndex(where: { $0.id == id }) else { return }
        let old = shelves[shelfIndex].items[itemIndex]
        shelves[shelfIndex].items[itemIndex] = ShelfItem(id: old.id, kind: .file(path: newURL.path), addedAt: old.addedAt)
        if shelves[shelfIndex].isCustomSaved {
            persist()
        }
    }

    func sortActiveShelf(by option: ShelfSortOption) {
        let sorted = activeShelf.items.sorted { lhs, rhs in
            switch option {
            case .nameAscending:
                let result = lhs.title.localizedStandardCompare(rhs.title)
                return result == .orderedSame ? lhs.addedAt > rhs.addedAt : result == .orderedAscending
            case .nameDescending:
                let result = lhs.title.localizedStandardCompare(rhs.title)
                return result == .orderedSame ? lhs.addedAt > rhs.addedAt : result == .orderedDescending
            case .newestFirst:
                return lhs.addedAt > rhs.addedAt
            case .oldestFirst:
                return lhs.addedAt < rhs.addedAt
            case .kind:
                if lhs.groupKind == rhs.groupKind {
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
                return ShelfGroupKind.allCases.firstIndex(of: lhs.groupKind)! < ShelfGroupKind.allCases.firstIndex(of: rhs.groupKind)!
            case .largestFirst:
                if lhs.fileSizeBytes == rhs.fileSizeBytes {
                    return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
                }
                return lhs.fileSizeBytes > rhs.fileSizeBytes
            }
        }
        guard let index = shelves.firstIndex(where: { $0.id == activeShelfID }) else { return }
        shelves[index].items = sorted
        activeSortOption = option
        if shelves[index].isCustomSaved {
            persist()
        }
    }

    // MARK: - Collection expansion

    func expandCollection() {
        guard activeShelf.items.count > 1 else { return }
        if selectedItemIDs.isEmpty, let first = activeShelf.items.first {
            selectedItemIDs = [first.id]
            selectionAnchorID = first.id
        }
        isCollectionExpanded = true
    }

    func collapseCollection() {
        isCollectionExpanded = false
    }

    func toggleCollectionExpansion() {
        guard activeShelf.items.count > 1 else { return }
        if isCollectionExpanded {
            collapseCollection()
        } else {
            expandCollection()
        }
    }

    func selectGroup(_ kind: ShelfGroupKind) {
        let matching = activeShelf.items.filter { $0.groupKind == kind }
        if groups.count == 1, let first = matching.first {
            selectedItemIDs = [first.id]
            selectionAnchorID = first.id
        } else {
            selectedItemIDs = Set(matching.map(\.id))
            selectionAnchorID = matching.first?.id
        }
        isCollectionExpanded = true
    }

    func addFromPasteboard() {
        let items = PasteboardReader.items(from: NSPasteboard.general)
        guard !items.isEmpty else {
            NSSound.beep()
            return
        }
        add(items)
    }

    // MARK: - Selection

    func selectOnly(_ id: UUID) {
        guard activeShelf.items.contains(where: { $0.id == id }) else { return }
        selectedItemIDs = [id]
        selectionAnchorID = id
    }

    func toggleSelection(_ id: UUID) {
        guard activeShelf.items.contains(where: { $0.id == id }) else { return }
        if selectedItemIDs.contains(id) {
            selectedItemIDs.remove(id)
        } else {
            selectedItemIDs.insert(id)
        }
        selectionAnchorID = id
    }

    func selectRange(to id: UUID) {
        let items = filteredItems
        guard let anchor = selectionAnchorID,
              let anchorIndex = items.firstIndex(where: { $0.id == anchor }),
              let targetIndex = items.firstIndex(where: { $0.id == id }) else {
            selectOnly(id)
            return
        }
        let lower = min(anchorIndex, targetIndex)
        let upper = max(anchorIndex, targetIndex)
        selectedItemIDs = Set(items[lower...upper].map(\.id))
    }

    func handleSelectionClick(on id: UUID, modifiers: NSEvent.ModifierFlags) {
        if modifiers.contains(.command) || modifiers.contains(.control) {
            toggleSelection(id)
        } else if modifiers.contains(.shift) {
            selectRange(to: id)
        } else {
            selectOnly(id)
        }
    }

    func selectAllVisible() {
        let items = filteredItems
        guard !items.isEmpty else { return }
        selectedItemIDs = Set(items.map(\.id))
        selectionAnchorID = items.first?.id
    }

    func clearSelection() {
        selectedItemIDs.removeAll()
        selectionAnchorID = nil
    }

    private func pruneSelectionToVisibleItems() {
        let visibleIDs = Set(filteredItems.map(\.id))
        selectedItemIDs.formIntersection(visibleIDs)
        if let anchor = selectionAnchorID, !visibleIDs.contains(anchor) {
            selectionAnchorID = nil
        }
    }

    // MARK: - Selection actions

    func openSelected() {
        for item in selectedItems {
            item.open()
        }
    }

    func copySelectedToPasteboard() {
        ShelfPasteboard.copy(selectedItems)
    }

    func revealSelectedInFinder() {
        let urls = selectedItems.compactMap(\.localFileURL)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    // MARK: - Shelves

    func selectShelf(_ id: UUID) {
        guard shelves.contains(where: { $0.id == id }) else { return }
        activeShelfID = id
        clearSelection()
        activeSortOption = nil
        query = ""
        isCollectionExpanded = false
    }

    func createShelf() {
        // Switch to a fresh, empty temporary shelf (not persisted).
        if let existingTempIndex = shelves.firstIndex(where: { !$0.isCustomSaved }) {
            shelves[existingTempIndex] = Shelf(name: "Temporary Shelf", isCustomSaved: false)
            activeShelfID = shelves[existingTempIndex].id
        } else {
            let shelf = Shelf(name: "Temporary Shelf", isCustomSaved: false)
            shelves.insert(shelf, at: 0)
            activeShelfID = shelf.id
        }
        clearSelection()
        activeSortOption = nil
        query = ""
        isCollectionExpanded = false
        cleanupOrphanedImages()
    }

    @discardableResult
    func saveActiveAsCustomShelf(named rawName: String) -> Shelf? {
        let items = activeShelf.items
        guard !items.isEmpty else { return nil }
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Custom Shelf \(customShelves.count + 1)" : trimmed
        let saved = Shelf(name: name, items: items, isCustomSaved: true)
        shelves.append(saved)
        activeShelfID = saved.id
        persist()
        return saved
    }

    func deleteCustomShelf(_ id: UUID) {
        guard let index = shelves.firstIndex(where: { $0.id == id && $0.isCustomSaved }) else { return }
        let wasActive = activeShelfID == id
        shelves.remove(at: index)
        if wasActive {
            if let temp = shelves.first(where: { !$0.isCustomSaved }) {
                activeShelfID = temp.id
            } else {
                let shelf = Shelf(name: "Temporary Shelf", isCustomSaved: false)
                shelves.insert(shelf, at: 0)
                activeShelfID = shelf.id
            }
            clearSelection()
            activeSortOption = nil
            query = ""
            isCollectionExpanded = false
        }
        persist()
        cleanupOrphanedImages()
    }

    func deleteActiveShelf() {
        if activeShelf.isCustomSaved {
            deleteCustomShelf(activeShelf.id)
            return
        }
        clearActive()
    }

    func clearAll() {
        let shelf = Shelf(name: "Temporary Shelf", isCustomSaved: false)
        shelves = [shelf]
        activeShelfID = shelf.id
        clearSelection()
        activeSortOption = nil
        query = ""
        isCollectionExpanded = false
        persist()
        cleanupOrphanedImages()
    }

    /// Changes where Thaila stores custom shelves and saved images, migrating
    /// existing data safely without losing files. Pass `nil` to reset to the
    /// default Application Support folder.
    func changeDataDirectory(to customURL: URL?) throws {
        let fm = FileManager.default
        let defaultDir = AppPaths.defaultSupportDirectory.standardizedFileURL
        let normalizedCustom = customURL?.standardizedFileURL == defaultDir ? nil : customURL
        let oldDir = AppPaths.supportDirectory.standardizedFileURL
        let targetDir = (normalizedCustom ?? defaultDir).standardizedFileURL

        try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        guard fm.isWritableFile(atPath: targetDir.path) else {
            throw NSError(
                domain: "com.sahilver.dev.thaila.storage",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The selected folder is not writable."]
            )
        }

        if oldDir == targetDir {
            ThailaPreferences.customDataDirectoryURL = normalizedCustom
            dataDirectoryURL = AppPaths.supportDirectory
            return
        }

        let targetImagesDir = targetDir.appendingPathComponent("images", isDirectory: true)
        try fm.createDirectory(at: targetImagesDir, withIntermediateDirectories: true)

        // Copy all referenced image files (temporary + custom saved) into the new folder.
        let referencedNames: Set<String> = Set(
            shelves.flatMap(\.items).compactMap { item in
                if case .image(let fileName) = item.kind { return fileName }
                return nil
            }
        )
        let oldImagesDir = oldDir.appendingPathComponent("images", isDirectory: true)
        for fileName in referencedNames {
            let source = oldImagesDir.appendingPathComponent(fileName)
            let dest = targetImagesDir.appendingPathComponent(fileName)
            if fm.fileExists(atPath: source.path), !fm.fileExists(atPath: dest.path) {
                try fm.copyItem(at: source, to: dest)
            }
        }

        // If the destination already contains saved custom shelves (e.g. a synced
        // folder), merge any shelves not already present in memory.
        let targetDB = targetDir.appendingPathComponent("shelves.json")
        if let data = try? Data(contentsOf: targetDB),
           let existing = try? JSONDecoder().decode(Database.self, from: data) {
            let existingIDs = Set(shelves.map(\.id))
            let imported = existing.shelves.filter { $0.isCustomSaved && !existingIDs.contains($0.id) }
            if !imported.isEmpty {
                shelves.append(contentsOf: imported)
            }
        }

        // Switch active directory and persist custom shelves into the new location.
        ThailaPreferences.customDataDirectoryURL = normalizedCustom
        dataDirectoryURL = AppPaths.supportDirectory
        persist()

        // Clean up the old database & migrated image files after the copy succeeded.
        let oldDB = oldDir.appendingPathComponent("shelves.json")
        try? fm.removeItem(at: oldDB)
        for fileName in referencedNames {
            let source = oldImagesDir.appendingPathComponent(fileName)
            try? fm.removeItem(at: source)
        }
    }

    /// Removes temporary pasted images before termination while keeping images
    /// referenced by custom saved shelves.
    func cleanupBeforeTermination() {
        let referencedNames: Set<String> = Set(
            customShelves.flatMap(\.items).compactMap { item in
                if case .image(let fileName) = item.kind { return fileName }
                return nil
            }
        )
        let dir = AppPaths.imagesDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        for file in files where !referencedNames.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func cleanupOrphanedImages() {
        let referencedNames: Set<String> = Set(
            shelves.flatMap(\.items).compactMap { item in
                if case .image(let fileName) = item.kind { return fileName }
                return nil
            }
        )
        let dir = AppPaths.imagesDirectory
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        for file in files where !referencedNames.contains(file.lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }

    private func mutateActiveShelf(_ transform: (inout Shelf) -> Void) {
        guard let index = shelves.firstIndex(where: { $0.id == activeShelfID }) else { return }
        var shelf = shelves[index]
        transform(&shelf)
        shelves[index] = shelf
        let validIDs = Set(shelf.items.map(\.id))
        selectedItemIDs.formIntersection(validIDs)
        if let anchor = selectionAnchorID, !validIDs.contains(anchor) {
            selectionAnchorID = nil
        }
        if shelf.isCustomSaved {
            persist()
        }
    }

    private func persist() {
        let saved = customShelves
        if saved.isEmpty {
            try? FileManager.default.removeItem(at: AppPaths.databaseURL)
            return
        }
        let database = Database(shelves: saved, activeShelfID: nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(database) else { return }
        try? data.write(to: AppPaths.databaseURL, options: .atomic)
    }
}
