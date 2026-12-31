import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PasteboardReader {
    private static let imageTypeExtensions: [(type: NSPasteboard.PasteboardType, ext: String)] = [
        (.png, "png"),
        (NSPasteboard.PasteboardType(UTType.jpeg.identifier), "jpg"),
        (NSPasteboard.PasteboardType(UTType.webP.identifier), "webp"),
        (NSPasteboard.PasteboardType(UTType.gif.identifier), "gif"),
        (NSPasteboard.PasteboardType(UTType.heic.identifier), "heic"),
        (.tiff, "png"),
        (NSPasteboard.PasteboardType(UTType.image.identifier), "png"),
    ]

    private static let remoteImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "avif", "bmp", "tif", "tiff",
    ]

    static let supportedTypes: [NSPasteboard.PasteboardType] = {
        var types: [NSPasteboard.PasteboardType] = [.fileURL, .URL, .string, .html]
        for entry in imageTypeExtensions where !types.contains(entry.type) {
            types.append(entry.type)
        }
        for raw in NSFilePromiseReceiver.readableDraggedTypes {
            let pbType = NSPasteboard.PasteboardType(raw)
            if !types.contains(pbType) {
                types.append(pbType)
            }
        }
        return types
    }()

    static func canRead(_ pasteboard: NSPasteboard) -> Bool {
        guard let types = pasteboard.types else { return false }
        return types.contains(where: { supportedTypes.contains($0) })
    }

    static func hasAddableContent(_ pasteboard: NSPasteboard) -> Bool {
        guard canRead(pasteboard) else { return false }
        if hasFilePromises(pasteboard) {
            return true
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: false]) as? [URL],
           urls.contains(where: { $0.isFileURL || $0.scheme != nil }) {
            return true
        }
        if let strings = pasteboard.readObjects(forClasses: [NSString.self], options: nil) as? [String],
           strings.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return true
        }
        if pasteboard.string(forType: .html) != nil {
            return true
        }
        return hasDirectImageData(pasteboard)
    }

    static func hasFilePromises(_ pasteboard: NSPasteboard) -> Bool {
        guard let receivers = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver] else {
            return false
        }
        return !receivers.isEmpty
    }

    static func filePromiseReceivers(from pasteboard: NSPasteboard) -> [NSFilePromiseReceiver] {
        (pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver]) ?? []
    }

    /// Reads local file URLs (excluding web URLs).
    static func localFileItems(from pasteboard: NSPasteboard) -> [ShelfItem] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL],
              !urls.isEmpty else {
            return []
        }
        let items = urls
            .filter(\.isFileURL)
            .map { ShelfItem(kind: .file(path: $0.path)) }
        return deduplicated(items)
    }

    /// Reads an image directly embedded on the pasteboard (PNG, JPEG, WebP, GIF, HEIC, TIFF, or HTML data URI).
    static func directImageItem(from pasteboard: NSPasteboard) -> ShelfItem? {
        for entry in imageTypeExtensions {
            guard let data = pasteboard.data(forType: entry.type), !data.isEmpty else { continue }
            if entry.type == .tiff {
                if let image = NSImage(data: data), image.isValid, let fileName = saveImage(image) {
                    return ShelfItem(kind: .image(fileName: fileName))
                }
            } else if let fileName = saveImageData(data, preferredExtension: entry.ext) {
                return ShelfItem(kind: .image(fileName: fileName))
            }
        }
        if let image = NSImage(pasteboard: pasteboard), image.isValid, let fileName = saveImage(image) {
            return ShelfItem(kind: .image(fileName: fileName))
        }
        if let html = pasteboard.string(forType: .html),
           let src = extractImageSource(fromHTML: html),
           src.lowercased().hasPrefix("data:image/"),
           let fileName = saveDataURIImage(src) {
            return ShelfItem(kind: .image(fileName: fileName))
        }
        return nil
    }

    /// Extracts a remote image URL from browser drag HTML (`<img src="...">`) or a direct image URL.
    static func remoteImageURL(from pasteboard: NSPasteboard) -> URL? {
        if let html = pasteboard.string(forType: .html),
           let src = extractImageSource(fromHTML: html),
           let url = URL(string: src),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return url
        }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: false]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] {
            for url in urls where !url.isFileURL {
                let scheme = url.scheme?.lowercased()
                guard scheme == "http" || scheme == "https" else { continue }
                if remoteImageExtensions.contains(url.pathExtension.lowercased()) {
                    return url
                }
            }
        }
        return nil
    }

    /// Imports a received promised file (storing images in `AppPaths.imagesDirectory`
    /// so they participate in Thaila's image lifecycle and custom-shelf migration).
    static func shelfItem(fromPromisedFileAt url: URL) -> ShelfItem {
        let ext = url.pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext), type.conforms(to: .image) {
            let safeExt = ext.isEmpty ? "png" : ext
            let fileName = UUID().uuidString + "." + safeExt
            let dest = AppPaths.imageURL(named: fileName)
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                try? FileManager.default.removeItem(at: url)
                return ShelfItem(kind: .image(fileName: fileName))
            } catch {
                // Fall back to referencing the promised file directly.
            }
        }
        return ShelfItem(kind: .file(path: url.path))
    }

    /// Downloads a remote image URL dragged from a browser and saves it to `AppPaths.imagesDirectory`.
    static func downloadRemoteImage(from url: URL) async -> ShelfItem? {
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              !data.isEmpty else {
            return nil
        }
        let mimeExt = (response as? HTTPURLResponse)?.mimeType.flatMap { mime in
            UTType(mimeType: mime)?.preferredFilenameExtension
        }
        let urlExt = url.pathExtension.lowercased()
        let preferredExt = mimeExt ?? (remoteImageExtensions.contains(urlExt) ? urlExt : "png")
        guard let fileName = saveImageData(data, preferredExtension: preferredExt) else {
            return nil
        }
        return ShelfItem(kind: .image(fileName: fileName))
    }

    static func items(from pasteboard: NSPasteboard) -> [ShelfItem] {
        let localFiles = localFileItems(from: pasteboard)
        if !localFiles.isEmpty {
            return localFiles
        }

        // Check embedded image data before web URLs so dragging or copying an
        // image from a browser captures the image instead of only its URL.
        if let imageItem = directImageItem(from: pasteboard) {
            return [imageItem]
        }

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
        return deduplicated(result)
    }

    private static func hasDirectImageData(_ pasteboard: NSPasteboard) -> Bool {
        for entry in imageTypeExtensions {
            if let data = pasteboard.data(forType: entry.type), !data.isEmpty {
                return true
            }
        }
        if let image = NSImage(pasteboard: pasteboard), image.isValid {
            return true
        }
        return false
    }

    private static func saveImageData(_ data: Data, preferredExtension: String) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else {
            return nil
        }
        var ext = preferredExtension
        if let uti = CGImageSourceGetType(source) as String?,
           let detectedExt = UTType(uti)?.preferredFilenameExtension {
            ext = detectedExt
        }
        let fileName = UUID().uuidString + "." + (ext.isEmpty ? "png" : ext)
        do {
            try data.write(to: AppPaths.imageURL(named: fileName), options: .atomic)
            return fileName
        } catch {
            return nil
        }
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

    private static func saveDataURIImage(_ uri: String) -> String? {
        guard let commaIndex = uri.firstIndex(of: ",") else { return nil }
        let header = String(uri[..<commaIndex]).lowercased()
        let payload = String(uri[uri.index(after: commaIndex)...])
        guard header.contains(";base64"),
              let data = Data(base64Encoded: payload, options: .ignoreUnknownCharacters) else {
            return nil
        }
        let ext: String
        if header.contains("image/jpeg") || header.contains("image/jpg") {
            ext = "jpg"
        } else if header.contains("image/webp") {
            ext = "webp"
        } else if header.contains("image/gif") {
            ext = "gif"
        } else {
            ext = "png"
        }
        return saveImageData(data, preferredExtension: ext)
    }

    private static func extractImageSource(fromHTML html: String) -> String? {
        let pattern = #"<img\b[^>]*?\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)')"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        guard let match = regex.firstMatch(in: html, options: [], range: range) else {
            return nil
        }
        for group in 1...2 {
            let groupRange = match.range(at: group)
            if groupRange.location != NSNotFound, let swiftRange = Range(groupRange, in: html) {
                return String(html[swiftRange])
                    .replacingOccurrences(of: "&amp;", with: "&")
            }
        }
        return nil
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
