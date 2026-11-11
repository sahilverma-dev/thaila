import AppKit
import Foundation

enum PasteboardReader {
    static let supportedTypes: [NSPasteboard.PasteboardType] = [
        .fileURL, .URL, .string, .png, .tiff,
    ]

    static func canRead(_ pasteboard: NSPasteboard) -> Bool {
        guard let types = pasteboard.types else { return false }
        return types.contains(where: { supportedTypes.contains($0) })
    }

    static func hasAddableContent(_ pasteboard: NSPasteboard) -> Bool {
        guard canRead(pasteboard) else { return false }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: false]) as? [URL],
           urls.contains(where: { $0.isFileURL || $0.scheme != nil }) {
            return true
        }
        if let strings = pasteboard.readObjects(forClasses: [NSString.self], options: nil) as? [String],
           strings.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return true
        }
        return image(from: pasteboard) != nil
    }

    static func items(from pasteboard: NSPasteboard) -> [ShelfItem] {
        var result: [ShelfItem] = []

        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: false]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            for url in urls {
                if url.isFileURL {
                    result.append(ShelfItem(kind: .file(path: url.path)))
                } else if url.scheme != nil {
                    result.append(ShelfItem(kind: .link(urlString: url.absoluteString)))
                }
            }
        }
        if !result.isEmpty { return deduplicated(result) }

        if let strings = pasteboard.readObjects(forClasses: [NSString.self], options: nil) as? [String] {
            for raw in strings {
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                if let url = URL(string: text),
                   let scheme = url.scheme?.lowercased(),
                   ["http", "https", "mailto", "ftp"].contains(scheme) {
                    result.append(ShelfItem(kind: .link(urlString: url.absoluteString)))
                } else {
                    result.append(ShelfItem(kind: .text(text)))
                }
            }
        }
        if !result.isEmpty { return deduplicated(result) }

        if let image = image(from: pasteboard), let fileName = saveImage(image) {
            result.append(ShelfItem(kind: .image(fileName: fileName)))
        }
        return result
    }

    private static func image(from pasteboard: NSPasteboard) -> NSImage? {
        if let image = NSImage(pasteboard: pasteboard), image.isValid {
            return image
        }
        for type in [NSPasteboard.PasteboardType.png, NSPasteboard.PasteboardType.tiff] {
            if let data = pasteboard.data(forType: type), let image = NSImage(data: data), image.isValid {
                return image
            }
        }
        return nil
    }

    private static func saveImage(_ image: NSImage) -> String? {
        let tiff = image.tiffRepresentation ?? Data()
        let bitmap = NSBitmapImageRep(data: tiff)
        let data = bitmap?.representation(using: .png, properties: [:]) ?? tiff
        guard !data.isEmpty else { return nil }
        let fileName = UUID().uuidString + ".png"
        do {
            try data.write(to: AppPaths.imageURL(named: fileName), options: .atomic)
            return fileName
        } catch {
            return nil
        }
    }

    private static func deduplicated(_ items: [ShelfItem]) -> [ShelfItem] {
        var seen = Set<String>()
        var output: [ShelfItem] = []
        for item in items where seen.insert(item.kindKey).inserted {
            output.append(item)
        }
        return output
    }
}
