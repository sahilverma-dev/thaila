import Foundation

enum AppPaths {
    static var defaultSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let directory = base.appendingPathComponent("Thaila", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static var isUsingCustomDirectory: Bool {
        ThailaPreferences.customDataDirectoryURL != nil
    }

    static var supportDirectory: URL {
        if let custom = ThailaPreferences.customDataDirectoryURL {
            do {
                try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
                if FileManager.default.isWritableFile(atPath: custom.path) {
                    return custom
                }
            } catch {
                // Fall back to default Application Support directory if custom volume is unavailable.
            }
        }
        return defaultSupportDirectory
    }

    static var databaseURL: URL {
        supportDirectory.appendingPathComponent("shelves.json")
    }

    static var imagesDirectory: URL {
        let directory = supportDirectory.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func imageURL(named fileName: String) -> URL {
        imagesDirectory.appendingPathComponent(fileName)
    }
}
