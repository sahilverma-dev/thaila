import AppKit
import AVFoundation
import Foundation
import ImageIO
import QuickLookThumbnailing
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
            let lowerExt = ext.lowercased()
            if let type = UTType(filenameExtension: ext) {
                if type.conforms(to: .image) { return .images }
                if type.conforms(to: .movie) || type.conforms(to: .video) { return .videos }
            }
            if Self.fallbackVideoExtensions.contains(lowerExt) {
                return .videos
            }
            if let type = UTType(filenameExtension: ext) {
                if type.conforms(to: .audio) { return .audio }
                if type.conforms(to: .archive) || type.conforms(to: .diskImage) { return .archives }
                if type.conforms(to: .pdf) || type.conforms(to: .text) || type.conforms(to: .spreadsheet)
                    || type.conforms(to: .presentation) || type.conforms(to: .sourceCode)
                    || type.conforms(to: .rtf) || type.conforms(to: .html) || type.conforms(to: .content) {
                    return .documents
                }
            }
            return .other
        }
    }

    private static let fallbackVideoExtensions: Set<String> = [
        "mkv", "webm", "flv", "wmv", "avi", "m4v", "mov", "mp4", "mts", "m2ts", "ogv", "3gp", "3g2",
    ]

    var isImage: Bool {
        groupKind == .images
    }

    var supportsThumbnailPreview: Bool {
        groupKind == .images || groupKind == .videos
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

    /// Thumbnail for image/video files, standard file icon otherwise.
    func previewImage(maxPixel: CGFloat = 512) -> NSImage {
        guard supportsThumbnailPreview, let url = localFileURL else {
            return icon
        }
        if groupKind == .videos {
            return ShelfThumbnailCache.shared.bestCachedThumbnail(for: url, preferredMaxPixel: maxPixel) ?? icon
        }
        return ShelfThumbnailCache.shared.thumbnail(for: url, maxPixel: maxPixel) ?? icon
    }
}

final class ShelfThumbnailCache: @unchecked Sendable {
    static let shared = ShelfThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()
    private let queue = DispatchQueue(label: "com.sahilver.dev.thaila.thumbnails", qos: .userInitiated, attributes: .concurrent)

    private init() {
        cache.countLimit = 200
    }

    func cachedThumbnail(for url: URL, maxPixel: CGFloat) -> NSImage? {
        let key = cacheKey(for: url, maxPixel: maxPixel)
        return cache.object(forKey: key)
    }

    func bestCachedThumbnail(for url: URL, preferredMaxPixel: CGFloat) -> NSImage? {
        let candidates: [CGFloat] = [preferredMaxPixel, 512, 360, 256, 96]
        for size in candidates {
            if let cached = cachedThumbnail(for: url, maxPixel: size) {
                return cached
            }
        }
        return nil
    }

    func loadThumbnail(for url: URL, kind: ShelfGroupKind = .images, maxPixel: CGFloat) async -> NSImage? {
        if let cached = cachedThumbnail(for: url, maxPixel: maxPixel) {
            return cached
        }
        switch kind {
        case .videos:
            let image = await generateVideoThumbnail(for: url, maxPixel: maxPixel)
            if let image {
                cache.setObject(image, forKey: cacheKey(for: url, maxPixel: maxPixel))
            }
            return image
        default:
            return await withCheckedContinuation { continuation in
                queue.async { [weak self] in
                    let image = self?.thumbnail(for: url, maxPixel: maxPixel)
                    continuation.resume(returning: image)
                }
            }
        }
    }

    func loadThumbnail(for url: URL, kind: ShelfGroupKind = .images, maxPixel: CGFloat, completion: @escaping (NSImage?) -> Void) {
        if let cached = cachedThumbnail(for: url, maxPixel: maxPixel) {
            completion(cached)
            return
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            let image = await self?.loadThumbnail(for: url, kind: kind, maxPixel: maxPixel)
            await MainActor.run {
                completion(image)
            }
        }
    }

    func thumbnail(for url: URL, maxPixel: CGFloat) -> NSImage? {
        let key = cacheKey(for: url, maxPixel: maxPixel)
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

    private func cacheKey(for url: URL, maxPixel: CGFloat) -> NSString {
        "\(url.path)#\(Int(maxPixel))" as NSString
    }

    private func generateVideoThumbnail(for url: URL, maxPixel: CGFloat) async -> NSImage? {
        if let avImage = await generateAVVideoThumbnail(for: url, maxPixel: maxPixel) {
            return avImage
        }
        return await generateQuickLookThumbnail(for: url, maxPixel: maxPixel)
    }

    private func generateAVVideoThumbnail(for url: URL, maxPixel: CGFloat) async -> NSImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity

        var targetTime = CMTime(seconds: 0.5, preferredTimescale: 600)
        if let duration = try? await asset.load(.duration),
           duration.isNumeric,
           duration.seconds.isFinite,
           duration.seconds > 0 {
            targetTime = CMTime(seconds: min(1.0, duration.seconds * 0.1), preferredTimescale: 600)
        }

        if let cgImage = try? await generator.image(at: targetTime).image {
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        if targetTime != .zero, let cgImage = try? await generator.image(at: .zero).image {
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        return nil
    }

    private func generateQuickLookThumbnail(for url: URL, maxPixel: CGFloat) async -> NSImage? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: maxPixel, height: maxPixel),
            scale: 1.0,
            representationTypes: .thumbnail
        )
        guard let representation = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let cgImage = representation.cgImage
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
}

struct ShelfItemMetadata: Equatable {
    let byteCount: Int64
    let pixelSize: CGSize?
    let pageCount: Int?
    let isDirectory: Bool
    let directoryItemCount: Int?
    let fileExtension: String?

    var formattedSize: String {
        ShelfByteFormatter.string(fromByteCount: byteCount)
    }

    func primaryMeta(for item: ShelfItem) -> String {
        switch item.kind {
        case .file, .image:
            if isDirectory {
                return "Folder"
            }
            return formattedSize
        case .link(let urlString):
            return URL(string: urlString)?.host ?? "Link"
        case .text(let text):
            let count = text.count
            return "\(count) char\(count == 1 ? "" : "s")"
        }
    }

    func secondaryMeta(for item: ShelfItem) -> String? {
        switch item.kind {
        case .file, .image:
            if isDirectory {
                if let count = directoryItemCount {
                    return "\(count) item\(count == 1 ? "" : "s")"
                }
                return nil
            }
            if let pixelSize, pixelSize.width > 0, pixelSize.height > 0 {
                return "\(Int(pixelSize.width))×\(Int(pixelSize.height))"
            }
            if let pageCount, pageCount > 0 {
                return "\(pageCount) page\(pageCount == 1 ? "" : "s")"
            }
            if let ext = fileExtension, !ext.isEmpty {
                return ext.uppercased()
            }
            return nil
        case .link:
            return "Web Link"
        case .text:
            return "Text"
        }
    }

    func summary(for item: ShelfItem) -> String {
        switch item.kind {
        case .file, .image:
            if isDirectory {
                if let count = directoryItemCount {
                    return "\(count) item\(count == 1 ? "" : "s")"
                }
                return "Folder"
            }
            if let pixelSize, pixelSize.width > 0, pixelSize.height > 0 {
                return "\(formattedSize) · \(Int(pixelSize.width))×\(Int(pixelSize.height))"
            }
            if let pageCount, pageCount > 0 {
                return "\(formattedSize) · \(pageCount) page\(pageCount == 1 ? "" : "s")"
            }
            if let ext = fileExtension, !ext.isEmpty {
                return "\(formattedSize) · \(ext.uppercased())"
            }
            return formattedSize
        case .link(let urlString):
            return URL(string: urlString)?.host ?? "Link"
        case .text(let text):
            let count = text.count
            return "\(count) char\(count == 1 ? "" : "s")"
        }
    }
}

enum ShelfByteFormatter {
    static func string(fromByteCount bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB, .useTB]
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: max(0, bytes))
    }
}

final class ShelfMetadataCache {
    static let shared = ShelfMetadataCache()

    private final class Box: NSObject {
        let value: ShelfItemMetadata
        init(_ value: ShelfItemMetadata) { self.value = value }
    }

    private let cache = NSCache<NSString, Box>()
    private let queue = DispatchQueue(label: "com.sahilver.dev.thaila.metadata", qos: .userInitiated, attributes: .concurrent)

    private init() {
        cache.countLimit = 400
    }

    func cachedMetadata(for item: ShelfItem) -> ShelfItemMetadata? {
        guard let url = item.localFileURL else {
            return ShelfItemMetadata(byteCount: 0, pixelSize: nil, pageCount: nil, isDirectory: false, directoryItemCount: nil, fileExtension: nil)
        }
        return cache.object(forKey: url.path as NSString)?.value
    }

    func loadMetadata(for item: ShelfItem, completion: @escaping (ShelfItemMetadata) -> Void) {
        if let cached = cachedMetadata(for: item) {
            completion(cached)
            return
        }
        guard let url = item.localFileURL else {
            completion(ShelfItemMetadata(byteCount: 0, pixelSize: nil, pageCount: nil, isDirectory: false, directoryItemCount: nil, fileExtension: nil))
            return
        }
        let isImage = item.groupKind == .images
        queue.async { [weak self] in
            let metadata = Self.computeMetadata(for: url, readImageDimensions: isImage)
            self?.cache.setObject(Box(metadata), forKey: url.path as NSString)
            DispatchQueue.main.async {
                completion(metadata)
            }
        }
    }

    func totalBytes(for items: [ShelfItem]) -> Int64 {
        var total: Int64 = 0
        for item in items {
            if let cached = cachedMetadata(for: item) {
                total += cached.byteCount
            } else {
                total += item.fileSizeBytes
            }
        }
        return total
    }

    private static func computeMetadata(for url: URL, readImageDimensions: Bool) -> ShelfItemMetadata {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
        let isDir = values?.isDirectory == true
        if isDir {
            let count = (try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ))?.count
            return ShelfItemMetadata(
                byteCount: 0,
                pixelSize: nil,
                pageCount: nil,
                isDirectory: true,
                directoryItemCount: count,
                fileExtension: nil
            )
        }
        let bytes = Int64(values?.fileSize ?? 0)
        var pixelSize: CGSize?
        if readImageDimensions,
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
           let height = props[kCGImagePropertyPixelHeight] as? CGFloat {
            let orientation = (props[kCGImagePropertyOrientation] as? UInt32) ?? 1
            // Orientations 5...8 are 90°/270° rotated.
            if (5...8).contains(orientation) {
                pixelSize = CGSize(width: height, height: width)
            } else {
                pixelSize = CGSize(width: width, height: height)
            }
        }
        let ext = url.pathExtension.isEmpty ? nil : url.pathExtension
        var pageCount: Int?
        if ext?.lowercased() == "pdf",
           let pdf = CGPDFDocument(url as CFURL),
           pdf.numberOfPages > 0 {
            pageCount = pdf.numberOfPages
        }
        return ShelfItemMetadata(
            byteCount: bytes,
            pixelSize: pixelSize,
            pageCount: pageCount,
            isDirectory: false,
            directoryItemCount: nil,
            fileExtension: ext
        )
    }
}
