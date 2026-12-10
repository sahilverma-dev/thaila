import AppKit
import Foundation
import UniformTypeIdentifiers

/// Performs the real system actions behind Thaila's contextual action menu.
final class ShelfActionService: NSObject, NSSharingServiceDelegate {
    static let shared = ShelfActionService()

    private override init() {
        super.init()
    }

    // MARK: - Open With / Finder

    func defaultApplication(for items: [ShelfItem]) -> URL? {
        guard let first = items.compactMap(\.localFileURL).first else { return nil }
        return NSWorkspace.shared.urlForApplication(toOpen: first)
    }

    func applications(for items: [ShelfItem]) -> [URL] {
        guard let first = items.compactMap(\.localFileURL).first else { return [] }
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: first)
        return apps
            .filter { $0.pathExtension.lowercased() == "app" }
            .sorted {
                $0.deletingPathExtension().lastPathComponent.localizedCaseInsensitiveCompare(
                    $1.deletingPathExtension().lastPathComponent
                ) == .orderedAscending
            }
    }

    func open(_ items: [ShelfItem], withApplicationAt appURL: URL) {
        let urls = items.compactMap(\.localFileURL)
        guard !urls.isEmpty else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open(urls, withApplicationAt: appURL, configuration: configuration) { _, error in
            if let error {
                DispatchQueue.main.async {
                    self.presentError("Could not open with \(appURL.deletingPathExtension().lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
    }

    func chooseApplication() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Open With"
        panel.prompt = "Open"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    func openWithOther(_ items: [ShelfItem]) {
        guard let appURL = chooseApplication() else { return }
        open(items, withApplicationAt: appURL)
    }

    func showInFinder(_ items: [ShelfItem]) {
        let urls = items.compactMap(\.localFileURL)
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    // MARK: - Sharing

    func shareItems(for items: [ShelfItem]) -> [Any] {
        items.compactMap { item in
            switch item.kind {
            case .file(let path):
                return URL(fileURLWithPath: path) as NSURL
            case .image(let fileName):
                return AppPaths.imageURL(named: fileName) as NSURL
            case .link(let urlString):
                if let url = URL(string: urlString) {
                    return url as NSURL
                }
                return urlString as NSString
            case .text(let text):
                return text as NSString
            }
        }
    }

    func canPerform(_ name: NSSharingService.Name, items: [ShelfItem]) -> Bool {
        guard let service = NSSharingService(named: name) else { return false }
        let shareItems = shareItems(for: items)
        guard !shareItems.isEmpty else { return false }
        return service.canPerform(withItems: shareItems)
    }

    @discardableResult
    func perform(_ name: NSSharingService.Name, items: [ShelfItem]) -> Bool {
        guard let service = NSSharingService(named: name) else { return false }
        let shareItems = shareItems(for: items)
        guard !shareItems.isEmpty, service.canPerform(withItems: shareItems) else { return false }
        service.delegate = self
        service.perform(withItems: shareItems)
        return true
    }

    func canAddToPhotos(_ items: [ShelfItem]) -> Bool {
        let media = items.filter(\.isMediaForPhotos)
        guard !media.isEmpty else { return false }
        return canPerform(.addToIPhoto, items: media)
    }

    func addToPhotos(_ items: [ShelfItem]) -> Bool {
        let media = items.filter(\.isMediaForPhotos)
        guard !media.isEmpty else { return false }
        return perform(.addToIPhoto, items: media)
    }

    /// Additional system share services available for the selected items,
    /// excluding the services already exposed as first-class menu items.
    func moreServices(for items: [ShelfItem]) -> [NSSharingService] {
        let shareItems = shareItems(for: items)
        guard !shareItems.isEmpty else { return [] }
        let shownTitles: Set<String> = ["AirDrop", "Mail", "Messages", "Add to Photos"]
        return NSSharingService.sharingServices(forItems: shareItems).filter { service in
            !shownTitles.contains(service.title) && service.canPerform(withItems: shareItems)
        }
    }

    @discardableResult
    func perform(service: NSSharingService, items: [ShelfItem]) -> Bool {
        let shareItems = shareItems(for: items)
        guard !shareItems.isEmpty, service.canPerform(withItems: shareItems) else { return false }
        service.delegate = self
        service.perform(withItems: shareItems)
        return true
    }

    // MARK: - Copy / Move to folder

    func chooseDestinationFolder(title: String, prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.prompt = prompt
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    func copyItems(_ items: [ShelfItem], to folder: URL) {
        let fileItems = items.filter { $0.localFileURL != nil }
        guard !fileItems.isEmpty else { return }
        for item in fileItems {
            guard let source = item.localFileURL else { continue }
            let destination = uniqueDestination(for: source, in: folder)
            do {
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                presentError("Could not copy \(item.title): \(error.localizedDescription)")
            }
        }
    }

    func moveItems(_ items: [ShelfItem], to folder: URL, store: ShelfStore) {
        let fileItems = items.filter { $0.localFileURL != nil }
        guard !fileItems.isEmpty else { return }
        for item in fileItems {
            guard let source = item.localFileURL else { continue }
            if source.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL {
                continue
            }
            let destination = uniqueDestination(for: source, in: folder)
            do {
                try FileManager.default.moveItem(at: source, to: destination)
                store.updateFilePath(for: item.id, to: destination)
            } catch {
                presentError("Could not move \(item.title): \(error.localizedDescription)")
            }
        }
    }

    private func uniqueDestination(for source: URL, in folder: URL) -> URL {
        var candidate = folder.appendingPathComponent(source.lastPathComponent)
        guard FileManager.default.fileExists(atPath: candidate.path) else { return candidate }
        let base = source.deletingPathExtension().lastPathComponent
        let ext = source.pathExtension
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            let name = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
            candidate = folder.appendingPathComponent(name)
            index += 1
        }
        return candidate
    }

    // MARK: - Images

    func imageItems(in items: [ShelfItem]) -> [ShelfItem] {
        items.filter(\.isImage)
    }

    func copyImages(_ items: [ShelfItem]) {
        let images = imageItems(in: items)
        guard !images.isEmpty else { return }
        var writers: [NSPasteboardWriting] = []
        for item in images {
            guard let url = item.localFileURL, let image = NSImage(contentsOf: url) else { continue }
            writers.append(image)
        }
        guard !writers.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(writers)
    }

    // MARK: - Thaila Link

    func copyThailaLink(for items: [ShelfItem], completion: ((Bool) -> Void)? = nil) {
        ThailaShareServer.shared.makeLink(for: items) { [weak self] url in
            guard let url else {
                self?.presentError("Thaila could not start its local sharing server. Check that local network access is allowed and try again.")
                completion?(false)
                return
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(url.absoluteString, forType: .string)
            completion?(true)
        }
    }

    // MARK: - iCloud

    func iCloudShareableURLs(in items: [ShelfItem]) -> [URL] {
        items.compactMap(\.localFileURL).filter { url in
            let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey])
            return values?.isUbiquitousItem == true
        }
    }

    func canShareViaICloud(_ items: [ShelfItem]) -> Bool {
        let urls = iCloudShareableURLs(in: items)
        guard !urls.isEmpty, let service = NSSharingService(named: .cloudSharing) else { return false }
        return service.canPerform(withItems: urls)
    }

    @discardableResult
    func shareViaICloud(_ items: [ShelfItem]) -> Bool {
        let urls = iCloudShareableURLs(in: items)
        guard !urls.isEmpty, let service = NSSharingService(named: .cloudSharing),
              service.canPerform(withItems: urls) else { return false }
        service.delegate = self
        service.perform(withItems: urls)
        return true
    }

    // MARK: - NSSharingServiceDelegate

    func sharingService(
        _ sharingService: NSSharingService,
        sourceWindowForShareItems items: [Any],
        sharingContentScope: UnsafeMutablePointer<NSSharingService.SharingContentScope>
    ) -> NSWindow? {
        NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible })
    }

    // MARK: - Custom Shelves

    func promptAndSaveCustomShelf(from store: ShelfStore) {
        guard !store.activeShelf.items.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "Save Custom Shelf"
        alert.informativeText = "Dropped files are temporary by default. Give this shelf a name to keep it saved across restarts."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.placeholderString = "Custom Shelf \(store.customShelves.count + 1)"
        if store.activeShelf.isCustomSaved {
            input.stringValue = "\(store.activeShelf.name) Copy"
        } else if store.groups.count == 1 {
            input.stringValue = store.groups[0].kind.displayName
        } else {
            input.stringValue = "Custom Shelf \(store.customShelves.count + 1)"
        }
        alert.accessoryView = input
        alert.window.initialFirstResponder = input

        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            store.saveActiveAsCustomShelf(named: input.stringValue)
        }
    }

    // MARK: - Errors

    func presentError(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Thaila"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
