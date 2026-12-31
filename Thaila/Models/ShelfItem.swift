import AppKit
import Foundation

enum ShelfItemKind: Codable, Equatable {
    case file(path: String)
    case link(urlString: String)
    case text(String)
    case image(fileName: String)
}

struct ShelfItem: Codable, Identifiable, Equatable {
    let id: UUID
    let kind: ShelfItemKind
    let addedAt: Date

    init(id: UUID = UUID(), kind: ShelfItemKind, addedAt: Date = Date()) {
        self.id = id
        self.kind = kind
        self.addedAt = addedAt
    }
}

extension ShelfItem {
    var title: String {
        switch kind {
        case .file(let path):
            return URL(fileURLWithPath: path).lastPathComponent
        case .link(let urlString):
            guard let url = URL(string: urlString), let host = url.host else { return urlString }
            return host
        case .text(let text):
            let singleLine = text
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            return singleLine.isEmpty ? "Text" : String(singleLine.prefix(90))
        case .image:
            return "Image"
        }
    }

    var subtitle: String {
        switch kind {
        case .file(let path):
            let url = URL(fileURLWithPath: path)
            let parent = url.deletingLastPathComponent().path
            let abbreviated = (parent as NSString).abbreviatingWithTildeInPath
            var isDirectory: ObjCBool = false
            FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
            return isDirectory.boolValue ? "Folder · \(abbreviated)" : abbreviated
        case .link(let urlString):
            return urlString
        case .text:
            return "Text snippet"
        case .image:
            return "Image"
        }
    }

    var icon: NSImage {
        switch kind {
        case .file(let path):
            return NSWorkspace.shared.icon(forFile: path)
        case .link:
            return NSImage(systemSymbolName: "link", accessibilityDescription: "Link") ?? NSImage()
        case .text:
            return NSImage(systemSymbolName: "doc.text", accessibilityDescription: "Text") ?? NSImage()
        case .image(let fileName):
            let url = AppPaths.imageURL(named: fileName)
            if let image = NSImage(contentsOf: url) {
                return image
            }
            return NSImage(systemSymbolName: "photo", accessibilityDescription: "Image") ?? NSImage()
        }
    }

    var openURL: URL? {
        switch kind {
        case .file(let path):
            return URL(fileURLWithPath: path)
        case .link(let urlString):
            return URL(string: urlString)
        case .text:
            return nil
        case .image(let fileName):
            return AppPaths.imageURL(named: fileName)
        }
    }

    var canQuickLook: Bool { openURL != nil }

    var kindKey: String {
        switch kind {
        case .file(let path): return "file:\(path)"
        case .link(let urlString): return "link:\(urlString)"
        case .text(let text): return "text:\(text)"
        case .image(let fileName): return "image:\(fileName)"
        }
    }

    func open() {
        switch kind {
        case .file(let path):
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        case .link(let urlString):
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        case .text:
            copyToPasteboard()
        case .image(let fileName):
            NSWorkspace.shared.open(AppPaths.imageURL(named: fileName))
        }
    }

    func revealInFinder() {
        guard let url = openURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copyToPasteboard() {
        ShelfPasteboard.copy([self])
    }

    var dragItemProvider: NSItemProvider {
        switch kind {
        case .file(let path):
            return NSItemProvider(object: URL(fileURLWithPath: path) as NSURL)
        case .link(let urlString):
            if let url = URL(string: urlString) {
                return NSItemProvider(object: url as NSURL)
            }
            return NSItemProvider(object: urlString as NSString)
        case .text(let text):
            return NSItemProvider(object: text as NSString)
        case .image(let fileName):
            return NSItemProvider(object: AppPaths.imageURL(named: fileName) as NSURL)
        }
    }
}

enum ShelfPasteboard {
    /// Copies one or more shelf items to the general pasteboard as native
    /// file URLs, URLs, strings and images so mixed selections paste cleanly
    /// into Finder, Mail, browsers, editors and chat apps.
    static func copy(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        var writers: [NSPasteboardWriting] = []
        for item in items {
            switch item.kind {
            case .file(let path):
                writers.append(URL(fileURLWithPath: path) as NSURL)
            case .link(let urlString):
                if let url = URL(string: urlString) {
                    writers.append(url as NSURL)
                } else {
                    writers.append(urlString as NSString)
                }
            case .text(let text):
                writers.append(text as NSString)
            case .image(let fileName):
                let url = AppPaths.imageURL(named: fileName)
                if let image = NSImage(contentsOf: url) {
                    writers.append(image)
                } else {
                    writers.append(url as NSURL)
                }
            }
        }
        if !writers.isEmpty {
            pasteboard.writeObjects(writers)
        }
    }

    /// Builds one pasteboard item for a multi-item AppKit dragging session.
    static func draggingPasteboardItem(for item: ShelfItem) -> NSPasteboardItem {
        let pasteboardItem = NSPasteboardItem()
        switch item.kind {
        case .file(let path):
            pasteboardItem.setString(URL(fileURLWithPath: path).absoluteString, forType: .fileURL)
        case .link(let urlString):
            pasteboardItem.setString(urlString, forType: .URL)
            pasteboardItem.setString(urlString, forType: .string)
        case .text(let text):
            pasteboardItem.setString(text, forType: .string)
        case .image(let fileName):
            let url = AppPaths.imageURL(named: fileName)
            if url.pathExtension.lowercased() == "png", let data = try? Data(contentsOf: url) {
                pasteboardItem.setData(data, forType: .png)
            }
            pasteboardItem.setString(url.absoluteString, forType: .fileURL)
        }
        return pasteboardItem
    }
}
