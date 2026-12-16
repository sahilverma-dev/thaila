import Darwin
import Foundation
import Network
import UniformTypeIdentifiers

/// A tiny read-only local web server used by "Copy Thaila Link…".
///
/// While Thaila is running, shared items are reachable on the local network via
/// an unguessable token URL (`http://<lan-ip>:<port>/s/<token>/…`). Only the
/// items explicitly shared are exposed; links/text are rendered as a simple
/// page and files are served read-only.
final class ThailaShareServer {
    static let shared = ThailaShareServer()

    private let queue = DispatchQueue(label: "com.sahilver.dev.thaila.share")
    private var listener: NWListener?
    private var startingListener: NWListener?
    private var readyPort: UInt16?
    private var sessions: [String: [ShelfItem]] = [:]
    private var pendingWaiters: [(UInt16?) -> Void] = []
    private var nextPort: UInt16 = 47321
    private let maxPort: UInt16 = 47335

    private init() {}

    /// Creates a share link for the given shelf items. The completion is called
    /// on the main queue with nil if the local server could not be started.
    func makeLink(for items: [ShelfItem], completion: @escaping (URL?) -> Void) {
        guard !items.isEmpty else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let snapshot = items

        queue.async { [weak self] in
            guard let self else { return }
            self.sessions[token] = snapshot
            if let port = self.readyPort, self.listener != nil {
                let url = self.linkURL(token: token, items: snapshot, port: port)
                DispatchQueue.main.async { completion(url) }
                return
            }
            self.pendingWaiters.append { [weak self] port in
                guard let self, let port else {
                    DispatchQueue.main.async { completion(nil) }
                    return
                }
                let url = self.linkURL(token: token, items: snapshot, port: port)
                DispatchQueue.main.async { completion(url) }
            }
            self.startLocked()
        }
    }

    // MARK: - Listener

    private func startLocked() {
        guard listener == nil, startingListener == nil else { return }
        nextPort = 47321
        tryStart(portNumber: nextPort)
    }

    private func tryStart(portNumber: UInt16) {
        guard let nwPort = NWEndpoint.Port(rawValue: portNumber) else {
            finishStarting(port: nil)
            return
        }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let candidate = try? NWListener(using: parameters, on: nwPort) else {
            if portNumber < maxPort {
                tryStart(portNumber: portNumber + 1)
            } else {
                finishStarting(port: nil)
            }
            return
        }
        startingListener = candidate
        candidate.stateUpdateHandler = { [weak self, weak candidate] state in
            guard let self, let candidate else { return }
            switch state {
            case .ready:
                self.listener = candidate
                self.startingListener = nil
                self.readyPort = portNumber
                self.finishStarting(port: portNumber)
            case .failed:
                candidate.cancel()
                guard self.startingListener === candidate else { return }
                self.startingListener = nil
                if portNumber < self.maxPort {
                    self.tryStart(portNumber: portNumber + 1)
                } else {
                    self.finishStarting(port: nil)
                }
            default:
                break
            }
        }
        candidate.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        candidate.start(queue: queue)
    }

    private func finishStarting(port: UInt16?) {
        if port == nil {
            listener = nil
            startingListener = nil
            readyPort = nil
        }
        let waiters = pendingWaiters
        pendingWaiters.removeAll()
        for waiter in waiters {
            waiter(port)
        }
    }

    private func linkURL(token: String, items: [ShelfItem], port: UInt16) -> URL? {
        let host = localIPAddress()
        if items.count == 1, let fileURL = items[0].localFileURL {
            var isDir: ObjCBool = false
            let isDirectory = FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir) && isDir.boolValue
            if isDirectory {
                return URL(string: "http://\(host):\(port)/s/\(token)/")
            }
            let name = encodePathComponent(fileURL.lastPathComponent)
            return URL(string: "http://\(host):\(port)/s/\(token)/\(name)")
        }
        return URL(string: "http://\(host):\(port)/s/\(token)/")
    }

    private func localIPAddress() -> String {
        var address: String?
        var fallback: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return "127.0.0.1" }
        defer { freeifaddrs(ifaddr) }
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(pointer.pointee.ifa_flags)
            guard let addr = pointer.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            guard (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &host,
                socklen_t(host.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ip = String(cString: host)
            if ip.hasPrefix("169.254.") { continue }
            let name = String(cString: pointer.pointee.ifa_name)
            if name.hasPrefix("en") || name.hasPrefix("bridge") {
                address = ip
                break
            }
            if fallback == nil { fallback = ip }
        }
        return address ?? fallback ?? "127.0.0.1"
    }

    // MARK: - HTTP handling

    private func handle(_ connection: NWConnection) {
        connection.stateUpdateHandler = { state in
            if case .failed = state { connection.cancel() }
        }
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data())
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var next = buffer
            if let data { next.append(data) }
            if let delimiter = next.range(of: Data("\r\n\r\n".utf8)) {
                let header = next.subdata(in: next.startIndex..<delimiter.lowerBound)
                self.respond(to: connection, requestHeader: String(decoding: header, as: UTF8.self))
                return
            }
            if isComplete || error != nil || next.count > 64 * 1024 {
                connection.cancel()
                return
            }
            self.receiveRequest(on: connection, buffer: next)
        }
    }

    private func respond(to connection: NWConnection, requestHeader: String) {
        guard let requestLine = requestHeader.split(separator: "\r\n").first else {
            sendStatus(400, "Bad Request", to: connection)
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendStatus(400, "Bad Request", to: connection)
            return
        }
        let method = String(parts[0])
        guard method == "GET" || method == "HEAD" else {
            sendStatus(405, "Method Not Allowed", to: connection)
            return
        }
        let headOnly = method == "HEAD"
        var path = String(parts[1])
        if let queryIndex = path.firstIndex(of: "?") {
            path = String(path[..<queryIndex])
        }
        let decoded = path.removingPercentEncoding ?? path
        let components = decoded.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard components.count >= 2, components[0] == "s", let items = sessions[components[1]] else {
            sendStatus(404, "Not Found", to: connection)
            return
        }
        let token = components[1]

        if components.count >= 4, components[2] == "item", let index = Int(components[3]),
           index >= 0, index < items.count, let fileURL = items[index].localFileURL {
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir)
            if exists && isDir.boolValue && components.count >= 5 {
                let relative = components.dropFirst(4).joined(separator: "/")
                let rootResolved = fileURL.resolvingSymlinksInPath().standardizedFileURL
                let target = fileURL.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
                guard target.path.hasPrefix(rootResolved.path + "/") else {
                    sendStatus(403, "Forbidden", to: connection)
                    return
                }
                serveFileOrDirectory(target, baseRoute: "/s/\(token)/item/\(index)", rootURL: rootResolved, to: connection, headOnly: headOnly)
                return
            }
            serveFileOrDirectory(fileURL, baseRoute: "/s/\(token)/item/\(index)", rootURL: fileURL.resolvingSymlinksInPath().standardizedFileURL, to: connection, headOnly: headOnly)
            return
        }
        if items.count == 1, let fileURL = items[0].localFileURL {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir), isDir.boolValue {
                let rootResolved = fileURL.resolvingSymlinksInPath().standardizedFileURL
                let target: URL
                if components.count >= 3 {
                    let relative = components.dropFirst(2).joined(separator: "/")
                    let candidate = fileURL.appendingPathComponent(relative).resolvingSymlinksInPath().standardizedFileURL
                    guard candidate.path.hasPrefix(rootResolved.path + "/") else {
                        sendStatus(403, "Forbidden", to: connection)
                        return
                    }
                    target = candidate
                } else {
                    target = rootResolved
                }
                serveFileOrDirectory(target, baseRoute: "/s/\(token)", rootURL: rootResolved, to: connection, headOnly: headOnly)
                return
            }
            serveFileOrDirectory(fileURL, baseRoute: "/s/\(token)", rootURL: fileURL.resolvingSymlinksInPath().standardizedFileURL, to: connection, headOnly: headOnly)
            return
        }
        sendHTML(page(for: items, token: token), to: connection, headOnly: headOnly)
    }

    private func serveFileOrDirectory(
        _ url: URL,
        baseRoute: String,
        rootURL: URL,
        to connection: NWConnection,
        headOnly: Bool
    ) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            sendStatus(404, "Not Found", to: connection)
            return
        }
        if isDir.boolValue {
            sendDirectoryListing(url, baseRoute: baseRoute, rootURL: rootURL, to: connection, headOnly: headOnly)
        } else {
            sendFile(url, to: connection, headOnly: headOnly)
        }
    }

    private func sendDirectoryListing(
        _ directoryURL: URL,
        baseRoute: String,
        rootURL: URL,
        to connection: NWConnection,
        headOnly: Bool
    ) {
        let entries = (try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let sorted = entries.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        let rootPath = rootURL.standardizedFileURL.path
        let currentPath = directoryURL.standardizedFileURL.path
        let relativePrefix: String
        if currentPath.count > rootPath.count {
            relativePrefix = String(currentPath.dropFirst(rootPath.count))
                .split(separator: "/")
                .map { encodePathComponent(String($0)) }
                .joined(separator: "/")
        } else {
            relativePrefix = ""
        }
        var rows = ""
        for entry in sorted {
            let name = htmlEscape(entry.lastPathComponent)
            let encoded = encodePathComponent(entry.lastPathComponent)
            let href = relativePrefix.isEmpty
                ? "\(baseRoute)/\(encoded)"
                : "\(baseRoute)/\(relativePrefix)/\(encoded)"
            let isSubdir = (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let suffix = isSubdir ? "/" : ""
            rows += "<section class=\"row\"><a href=\"\(href)\">\(name)\(suffix)</a><a class=\"button\" href=\"\(href)\">\(isSubdir ? "Open" : "Download")</a></section>\n"
        }
        if rows.isEmpty {
            rows = "<section><p class=\"muted\">This folder is empty.</p></section>\n"
        }
        let title = htmlEscape(directoryURL.lastPathComponent)
        let html = """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title) — Shared with Thaila</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 15px -apple-system, BlinkMacSystemFont, sans-serif; margin: 0; padding: 32px; background: #f5f5f7; color: #1d1d1f; }
        @media (prefers-color-scheme: dark) { body { background: #1c1c1e; color: #f5f5f7; } a { color: #6cb4ff; } .row, section { background: rgba(127,127,127,.12); } }
        main { max-width: 640px; margin: 0 auto; }
        h1 { font-size: 24px; margin-bottom: 4px; }
        .sub { opacity: .6; margin-top: 0; margin-bottom: 24px; }
        section { border-radius: 14px; padding: 16px; margin-bottom: 12px; }
        section.row { display: flex; justify-content: space-between; align-items: center; gap: 12px; }
        a { color: #0066cc; text-decoration: none; }
        a:hover { text-decoration: underline; }
        .muted { opacity: .6; font-size: 13px; }
        .button { display: inline-block; padding: 6px 12px; border-radius: 8px; background: #007aff; color: white !important; font-weight: 600; font-size: 13px; }
        </style>
        </head>
        <body><main>
        <h1>\(title)</h1>
        <p class="sub">\(sorted.count) item\(sorted.count == 1 ? "" : "s") · available while Thaila is running</p>
        \(rows)
        </main></body>
        </html>
        """
        sendHTML(html, to: connection, headOnly: headOnly)
    }

    private func sendFile(_ url: URL, to connection: NWConnection, headOnly: Bool) {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            sendStatus(404, "Not Found", to: connection)
            return
        }
        let fileSize: Int64
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber {
            fileSize = size.int64Value
        } else {
            try? handle.close()
            sendStatus(404, "Not Found", to: connection)
            return
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let name = url.lastPathComponent.replacingOccurrences(of: "\"", with: "")
        var header = "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: \(mime)\r\n"
        header += "Content-Length: \(fileSize)\r\n"
        header += "Content-Disposition: inline; filename=\"\(name)\"\r\n"
        header += "Cache-Control: no-store\r\n"
        header += "Connection: close\r\n\r\n"
        let headerData = Data(header.utf8)
        if headOnly {
            try? handle.close()
            connection.send(content: headerData, completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }
        connection.send(content: headerData, completion: .contentProcessed { [weak self] error in
            if error != nil {
                try? handle.close()
                connection.cancel()
                return
            }
            self?.streamNextChunk(from: handle, to: connection)
        })
    }

    private func streamNextChunk(from handle: FileHandle, to connection: NWConnection) {
        let chunkSize = 256 * 1024
        let chunk = (try? handle.read(upToCount: chunkSize)) ?? Data()
        if chunk.isEmpty {
            try? handle.close()
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            if error != nil {
                try? handle.close()
                connection.cancel()
                return
            }
            self?.streamNextChunk(from: handle, to: connection)
        })
    }

    private func sendHTML(_ html: String, to connection: NWConnection, headOnly: Bool) {
        let data = Data(html.utf8)
        var header = "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: text/html; charset=utf-8\r\n"
        header += "Content-Length: \(data.count)\r\n"
        header += "Cache-Control: no-store\r\n"
        header += "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        if !headOnly { payload.append(data) }
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func sendStatus(_ code: Int, _ reason: String, to connection: NWConnection) {
        let body = "\(code) \(reason)"
        let data = Data(body.utf8)
        let header = "HTTP/1.1 \(code) \(reason)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + data, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    // MARK: - HTML page

    private func page(for items: [ShelfItem], token: String) -> String {
        var sections = ""
        for (index, item) in items.enumerated() {
            let name = htmlEscape(item.title)
            switch item.kind {
            case .file, .image:
                if let fileURL = item.localFileURL {
                    var isDir: ObjCBool = false
                    let isDirectory = FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir) && isDir.boolValue
                    let href = isDirectory
                        ? "/s/\(token)/item/\(index)"
                        : "/s/\(token)/item/\(index)/\(encodePathComponent(fileURL.lastPathComponent))"
                    if item.isImage {
                        sections += "<section><a href=\"\(href)\"><img src=\"\(href)\" alt=\"\(name)\"></a><p>\(name)</p><p><a class=\"button\" href=\"\(href)\">Download</a></p></section>\n"
                    } else {
                        let label = isDirectory ? "Browse" : "Download"
                        sections += "<section class=\"row\"><a href=\"\(href)\">\(name)</a><a class=\"button\" href=\"\(href)\">\(label)</a></section>\n"
                    }
                }
            case .link(let urlString):
                sections += "<section class=\"row\"><a href=\"\(htmlEscape(urlString))\">\(name)</a><span class=\"muted\">\(htmlEscape(urlString))</span></section>\n"
            case .text(let text):
                sections += "<section><h2>\(name)</h2><pre>\(htmlEscape(text))</pre></section>\n"
            }
        }
        return """
        <!doctype html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>Shared with Thaila</title>
        <style>
        :root { color-scheme: light dark; }
        body { font: 15px -apple-system, BlinkMacSystemFont, sans-serif; margin: 0; padding: 32px; background: #f5f5f7; color: #1d1d1f; }
        @media (prefers-color-scheme: dark) { body { background: #1c1c1e; color: #f5f5f7; } a { color: #6cb4ff; } .row, section { background: rgba(127,127,127,.12); } }
        main { max-width: 640px; margin: 0 auto; }
        h1 { font-size: 26px; margin-bottom: 4px; }
        .sub { opacity: .6; margin-top: 0; margin-bottom: 24px; }
        section { border-radius: 14px; padding: 16px; margin-bottom: 12px; }
        section.row { display: flex; justify-content: space-between; align-items: center; gap: 12px; }
        section img { max-width: 100%; max-height: 320px; border-radius: 10px; display: block; margin: 0 auto 10px; }
        section p { margin: 6px 0; }
        pre { white-space: pre-wrap; word-break: break-word; margin: 8px 0 0; }
        a { color: #0066cc; text-decoration: none; }
        a:hover { text-decoration: underline; }
        .muted { opacity: .6; font-size: 13px; }
        .button { display: inline-block; padding: 6px 12px; border-radius: 8px; background: #007aff; color: white !important; font-weight: 600; font-size: 13px; }
        </style>
        </head>
        <body>
        <main>
        <h1>Shared with Thaila</h1>
        <p class="sub">\(items.count) item\(items.count == 1 ? "" : "s") · available while Thaila is running</p>
        \(sections)
        </main>
        </body>
        </html>
        """
    }

    private func htmlEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private func encodePathComponent(_ text: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "/?#%")
        return text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "file"
    }
}
