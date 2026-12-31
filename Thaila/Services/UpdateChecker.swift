import AppKit
import Foundation

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    struct ReleaseInfo: Equatable {
        let version: String
        let tagName: String
        let releaseURL: URL
        let dmgDownloadURL: URL?
        let notes: String?
    }

    enum Status: Equatable {
        case idle
        case checking
        case upToDate(Date)
        case updateAvailable(ReleaseInfo)
        case noReleasesPublished
        case failed(String)
    }

    @Published private(set) var status: Status = .idle

    private static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/sahilverma-dev/thaila/releases/latest")!
    private static let releasesListAPIURL = URL(string: "https://api.github.com/repos/sahilverma-dev/thaila/releases?per_page=1")!
    private static let automaticCheckInterval: TimeInterval = 60 * 60 * 24 // 24 hours

    private var activeTask: Task<Void, Never>?

    private init() {
        if let lastCheck = ThailaPreferences.lastUpdateCheckDate {
            status = .upToDate(lastCheck)
        }
    }

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var isChecking: Bool {
        if case .checking = status { return true }
        return false
    }

    func performAutomaticCheckIfNeeded() {
        guard ThailaPreferences.automaticallyCheckForUpdates else { return }
        if let lastCheck = ThailaPreferences.lastUpdateCheckDate,
           Date().timeIntervalSince(lastCheck) < Self.automaticCheckInterval {
            return
        }
        checkForUpdates(userInitiated: false)
    }

    func checkForUpdates(userInitiated: Bool = true) {
        activeTask?.cancel()
        status = .checking

        let installedVersion = currentVersion
        activeTask = Task { [weak self] in
            guard let self else { return }
            do {
                var request = URLRequest(url: Self.latestReleaseAPIURL)
                request.timeoutInterval = 15
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("Thaila/\(installedVersion)", forHTTPHeaderField: "User-Agent")

                let (data, response) = try await URLSession.shared.data(for: request)
                guard !Task.isCancelled else { return }

                guard let http = response as? HTTPURLResponse else {
                    if userInitiated {
                        self.status = .failed("Unexpected server response.")
                    } else {
                        self.status = .idle
                    }
                    return
                }

                let decoded: GitHubReleaseResponse
                if http.statusCode == 404 {
                    // Fall back to the most recent release (including beta prereleases)
                    // when no stable release has been published yet.
                    var listRequest = URLRequest(url: Self.releasesListAPIURL)
                    listRequest.timeoutInterval = 15
                    listRequest.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                    listRequest.setValue("Thaila/\(installedVersion)", forHTTPHeaderField: "User-Agent")

                    let (listData, listResponse) = try await URLSession.shared.data(for: listRequest)
                    guard !Task.isCancelled else { return }

                    guard let listHTTP = listResponse as? HTTPURLResponse,
                          (200...299).contains(listHTTP.statusCode),
                          let firstRelease = try JSONDecoder().decode([GitHubReleaseResponse].self, from: listData).first else {
                        let now = Date()
                        ThailaPreferences.lastUpdateCheckDate = now
                        self.status = userInitiated ? .noReleasesPublished : .upToDate(now)
                        return
                    }
                    decoded = firstRelease
                } else if (200...299).contains(http.statusCode) {
                    decoded = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
                } else {
                    if userInitiated {
                        self.status = .failed("GitHub returned HTTP \(http.statusCode).")
                    } else {
                        self.status = .idle
                    }
                    return
                }
                let latestVersion = Self.normalizedVersion(decoded.tagName)
                let now = Date()
                ThailaPreferences.lastUpdateCheckDate = now

                if Self.isVersion(latestVersion, newerThan: installedVersion),
                   let releaseURL = URL(string: decoded.htmlURL) {
                    let dmgURL = decoded.assets
                        .first(where: { $0.name.lowercased().hasSuffix(".dmg") })
                        .flatMap { URL(string: $0.browserDownloadURL) }
                    let info = ReleaseInfo(
                        version: latestVersion,
                        tagName: decoded.tagName,
                        releaseURL: releaseURL,
                        dmgDownloadURL: dmgURL,
                        notes: decoded.body?.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                    self.status = .updateAvailable(info)
                } else {
                    self.status = .upToDate(now)
                }
            } catch is CancellationError {
                return
            } catch {
                if userInitiated {
                    self.status = .failed(error.localizedDescription)
                } else {
                    self.status = .idle
                }
            }
        }
    }

    func openDownload(for release: ReleaseInfo) {
        NSWorkspace.shared.open(release.dmgDownloadURL ?? release.releaseURL)
    }

    func openReleaseNotes(for release: ReleaseInfo) {
        NSWorkspace.shared.open(release.releaseURL)
    }

    func copyBrewUpgradeCommand() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString("brew upgrade --cask thaila", forType: .string)
    }

    private static func normalizedVersion(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        return trimmed
    }

    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        let lhs = numericComponents(of: candidate)
        let rhs = numericComponents(of: current)
        let count = max(lhs.count, rhs.count)
        for index in 0..<count {
            let a = index < lhs.count ? lhs[index] : 0
            let b = index < rhs.count ? rhs[index] : 0
            if a != b {
                return a > b
            }
        }
        let lhsPre = prereleaseComponents(of: candidate)
        let rhsPre = prereleaseComponents(of: current)
        switch (lhsPre, rhsPre) {
        case (nil, .some):
            return true // Stable release is newer than prerelease of same version.
        case (.some, nil):
            return false
        case (nil, nil):
            return false
        case (.some(let a), .some(let b)):
            return a.localizedStandardCompare(b) == .orderedDescending
        }
    }

    private static func numericComponents(of version: String) -> [Int] {
        let core = version.split(separator: "-", maxSplits: 1).first.map(String.init) ?? version
        return core.split(separator: ".").map { part in
            Int(part.prefix(while: \.isNumber)) ?? 0
        }
    }

    private static func prereleaseComponents(of version: String) -> String? {
        let parts = version.split(separator: "-", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        return String(parts[1])
    }
}

private struct GitHubReleaseResponse: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let htmlURL: String
    let body: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
        case assets
    }
}
