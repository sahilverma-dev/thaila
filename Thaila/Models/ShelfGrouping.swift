import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ShelfGroupKind: String, CaseIterable, Hashable {
    case images, videos, documents, audio, archives, links, text, folders, other

    var displayName: String {
        switch self {
        case .images: return "Images"
        case .videos: return "Videos"
        case .documents: return "Documents"
        case .audio: return "Audio"
        case .archives: return "Archives"
        case .links: return "Links"
        case .text: return "Text"
        case .folders: return "Folders"
        case .other: return "Files"
        }
    }

    var singularName: String {
        switch self {
        case .images: return "Image"
        case .videos: return "Video"
        case .documents: return "Document"
        case .audio: return "Audio File"
        case .archives: return "Archive"
        case .links: return "Link"
        case .text: return "Text Snippet"
        case .folders: return "Folder"
        case .other: return "File"
        }
    }

    var systemImage: String {
        switch self {
        case .images: return "photo.on.rectangle"
        case .videos: return "film"
        case .documents: return "doc.text"
        case .audio: return "waveform"
        case .archives: return "archivebox"
        case .links: return "link"
        case .text: return "text.alignleft"
        case .folders: return "folder"
        case .other: return "doc"
        }
    }
}

struct ShelfGroup: Identifiable {
    let kind: ShelfGroupKind
    let items: [ShelfItem]

    var id: ShelfGroupKind { kind }

    var tickerTitle: String {
        if items.count == 1 {
            return "1 \(kind.singularName)"
        }
        return "\(items.count) \(kind.displayName)"
    }
}

enum ShelfSortOption: String, CaseIterable, Identifiable {
    case nameAscending
    case nameDescending
    case newestFirst
    case oldestFirst
    case kind
    case largestFirst

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending: return "Name (A–Z)"
        case .nameDescending: return "Name (Z–A)"
        case .newestFirst: return "Newest First"
        case .oldestFirst: return "Oldest First"
        case .kind: return "Type"
        case .largestFirst: return "Largest First"
        }
    }

    var systemImage: String {
        switch self {
        case .nameAscending: return "arrow.up"
        case .nameDescending: return "arrow.down"
        case .newestFirst: return "clock.arrow.circlepath"
        case .oldestFirst: return "clock"
        case .kind: return "square.grid.2x2"
        case .largestFirst: return "arrow.up.right"
        }
    }
}

extension ShelfItem {
    var groupKind: ShelfGroupKind {
        switch kind {
        case .image:
            return .images
        case .link:
            return .links
        case .text:
            return .text
        case .file(let path):
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                return .folders
            }
            let ext = URL(fileURLWithPath: path).pathExtension
            guard let type = UTType(filenameExtension: ext) else { return .other }
            if type.conforms(to: .image) { return .images }
            if type.conforms(to: .movie) || type.conforms(to: .video) { return .videos }
            if type.conforms(to: .audio) { return .audio }
            if type.conforms(to: .archive) || type.conforms(to: .diskImage) { return .archives }
            if type.conforms(to: .pdf) || type.conforms(to: .text) || type.conforms(to: .spreadsheet)
                || type.conforms(to: .presentation) || type.conforms(to: .sourceCode)
                || type.conforms(to: .rtf) || type.conforms(to: .html) || type.conforms(to: .content) {
                return .documents
            }
            return .other
        }
    }

    var isImage: Bool {
        groupKind == .images
    }

    var isMediaForPhotos: Bool {
        groupKind == .images || groupKind == .videos
    }

    /// A real local file on disk (shelf file or a pasted image stored in
    /// Application Support). Links and text snippets have no backing file.
    var localFileURL: URL? {
        switch kind {
        case .file(let path):
            return URL(fileURLWithPath: path)
        case .image(let fileName):
            return AppPaths.imageURL(named: fileName)
        case .link, .text:
            return nil
        }
    }

    var quickLookURL: URL? {
        localFileURL
    }

    var fileSizeBytes: Int64 {
        guard let url = localFileURL else { return 0 }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
        if values?.isDirectory == true {
            return 0
        }
        return Int64(values?.fileSize ?? 0)
    }

    /// 512px-max thumbnail for image files, standard file icon otherwise.
    func previewImage(maxPixel: CGFloat = 512) -> NSImage {
        guard groupKind == .images, let url = localFileURL else {
            return icon
        }
        return ShelfThumbnailCache.shared.thumbnail(for: url, maxPixel: maxPixel) ?? icon
    }
}

final class ShelfThumbnailCache {
    static let shared = ShelfThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "com.sahilver.dev.thaila.thumbnails", qos: .userInitiated, attributes: .concurrent)

    private init() {
        cache.countLimit = 200
    }

    func cachedThumbnail(for url: URL, maxPixel: CGFloat) -> NSImage? {
        let key = "\(url.path)#\(Int(maxPixel))" as NSString
        return cache.object(forKey: key)
    }

    func loadThumbnail(for url: URL, maxPixel: CGFloat, completion: @escaping (NSImage?) -> Void) {
        if let cached = cachedThumbnail(for: url, maxPixel: maxPixel) {
            completion(cached)
            return
        }
        queue.async { [weak self] in
            let image = self?.thumbnail(for: url, maxPixel: maxPixel)
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func thumbnail(for url: URL, maxPixel: CGFloat) -> NSImage? {
        let key = "\(url.path)#\(Int(maxPixel))" as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        cache.setObject(image, forKey: key)
        return image
    }
}
