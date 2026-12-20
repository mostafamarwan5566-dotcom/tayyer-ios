import Foundation
import Network
import UIKit

/// Small HTTP server that turns the iPhone into a web page any device on the
/// same Wi-Fi can open. No app, no account, no cable.
final class LocalServer {
    let queue = DispatchQueue(label: "tayyer.server")

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: HTTPConnection] = [:]
    private var completedChunks: [String: String] = [:]
    private(set) var port: UInt16 = 8787
    private(set) var pin: String = ""
    private(set) var isListening = false

    var onUpload: ((TransferFile) -> Void)?
    var onUploadProgress: ((String, Int, Int) -> Void)?
    var onText: ((String) -> Void)?

    static func partURL(uid: String) -> URL {
        // Keep partial uploads next to their final destination (hidden from
        // the file lists) so finishing an upload is a same-folder rename.
        Paths.received.appendingPathComponent(".tayyer-\(uid).part")
    }

    static func availableCapacity() -> Int64 {
        let url = Paths.received.resolvingSymlinksInPath()
        var lowest: Int64 = -1
        func merge(_ capacity: Int64) {
            guard capacity > 0 else { return }
            if lowest < 0 || capacity < lowest {
                lowest = capacity
            }
        }
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let capacity = values.volumeAvailableCapacity {
            merge(Int64(capacity))
        }
        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage {
            merge(capacity)
        }
        return lowest
    }

    func completedChunkName(_ uid: String) -> String? {
        completedChunks[uid]
    }

    func rememberCompletedChunk(_ uid: String, name: String) {
        if completedChunks.count > 400 {
            completedChunks.removeAll()
        }
        completedChunks[uid] = name
    }

    private func cleanupOldParts() {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: Paths.received,
            includingPropertiesForKeys: [.contentModificationDateKey]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-24 * 60 * 60)
        for item in items {
            let name = item.lastPathComponent
            guard name.hasPrefix(".tayyer-"), name.hasSuffix(".part") else { continue }
            let date = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            if date < cutoff {
                try? FileManager.default.removeItem(at: item)
            }
        }
    }

    func start(pin: String, completion: @escaping (UInt16?) -> Void) {
        stop()
        self.pin = pin
        completedChunks.removeAll()
        cleanupOldParts()
        listen(ports: Array(8787...8799), pin: pin, completion: completion)
    }

    func stop() {
        pause()
        pin = ""
    }

    /// Stops the listener but keeps the port and PIN, so the QR link stays the
    /// same when the app comes back from the background.
    func pause() {
        queue.sync {
            cancelAll()
        }
    }

    func resume(completion: @escaping (Bool) -> Void) {
        guard !pin.isEmpty else {
            completion(false)
            return
        }
        if isListening {
            completion(true)
            return
        }
        let expected = port
        queue.sync {
            cancelAll()
        }
        listen(ports: [expected], pin: pin) { bound in
            completion(bound != nil)
        }
    }

    private func cancelAll() {
        listener?.cancel()
        listener = nil
        isListening = false
        let open = connections.values
        connections.removeAll()
        open.forEach { $0.close() }
    }

    func isAuthorized(_ query: [String: String]) -> Bool {
        !pin.isEmpty && query["k"] == pin
    }

    func listOutbox() -> [TransferFile] {
        Paths.files(in: Paths.outbox)
    }

    func resolveFile(_ name: String) -> URL? {
        guard let parts = Paths.sanitizedRelativeComponents(name), !parts.isEmpty else { return nil }
        for directory in [Paths.outbox, Paths.received, Paths.inbox] {
            var url = directory
            for part in parts {
                url.appendPathComponent(part)
            }
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue {
                return url
            }
        }
        return nil
    }

    func deliverUpload(_ file: TransferFile) {
        DispatchQueue.main.async { [weak self] in self?.onUpload?(file) }
    }

    func deliverUploadProgress(name: String, received: Int, total: Int) {
        DispatchQueue.main.async { [weak self] in
            self?.onUploadProgress?(name, received, total)
        }
    }

    func deliverText(_ text: String) {
        DispatchQueue.main.async { [weak self] in self?.onText?(text) }
    }

    // MARK: private

    private func listen(ports: [UInt16], pin: String, completion: @escaping (UInt16?) -> Void) {
        guard let port = ports.first else {
            completion(nil)
            return
        }
        let rest = Array(ports.dropFirst())
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            listen(ports: rest, pin: pin, completion: completion)
            return
        }

        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        do {
            let listener = try NWListener(using: parameters, on: nwPort)
            listener.service = NWListener.Service(name: "Tayyer", type: "_tayyer._tcp")
            let box = BindBox()
            listener.stateUpdateHandler = { [weak self, weak listener] state in
                guard let self = self, let listener = listener else { return }
                switch state {
                case .ready:
                    box.bound = true
                    self.port = port
                    self.isListening = true
                    completion(port)
                case .failed:
                    if self.listener === listener {
                        listener.cancel()
                        self.listener = nil
                        self.isListening = false
                        if !box.bound {
                            if !rest.isEmpty {
                                self.listen(ports: rest, pin: pin, completion: completion)
                            } else {
                                completion(nil)
                            }
                        }
                    }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                guard let self = self else {
                    connection.cancel()
                    return
                }
                self.queue.async {
                    let http = HTTPConnection(connection: connection, server: self)
                    let key = ObjectIdentifier(http)
                    self.connections[key] = http
                    http.onClose = { [weak self] in
                        self?.queue.async { self?.connections.removeValue(forKey: key) }
                    }
                    http.start()
                }
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            listen(ports: rest, pin: pin, completion: completion)
        }
    }
}

private final class BindBox {
    var bound = false
}

final class HTTPConnection {
    private let connection: NWConnection
    private unowned let server: LocalServer
    var onClose: (() -> Void)?

    private var buffer = Data()
    private var headersDone = false
    private var responded = false
    private var closed = false
    private var stopReading = false

    private var method = ""
    private var path = ""
    private var query: [String: String] = [:]
    private var headers: [String: String] = [:]
    private var contentLength = 0
    private var bodyRead = 0

    private var uploadHandle: FileHandle?
    private var uploadTarget: URL?
    private var uploadName = ""
    private var chunkUID = ""
    private var chunkPart: URL?
    private var chunkName = ""
    private var chunkOffset = 0
    private var chunkTotal = 0
    private var chunkRelDir: [String] = []
    private var uploadDisplayPath = ""
    private var tempFileToDelete: URL?
    private var discardBody = false
    private var pendingCompletedName = ""
    private var pendingResponse: (status: Int, object: [String: Any])?
    private var streamHandle: FileHandle?
    private var lastProgressAt = Date.distantPast
    private var textData = Data()

    init(connection: NWConnection, server: LocalServer) {
        self.connection = connection
        self.server = server
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.close()
            default:
                break
            }
        }
        connection.start(queue: server.queue)
        receive()
    }

    func close() {
        guard !closed else { return }
        closed = true
        try? uploadHandle?.close()
        uploadHandle = nil
        if let target = uploadTarget {
            // A single-request upload that never finished is truncated; drop it.
            try? FileManager.default.removeItem(at: target)
        }
        uploadTarget = nil
        try? streamHandle?.close()
        streamHandle = nil
        if let temp = tempFileToDelete {
            try? FileManager.default.removeItem(at: temp)
            tempFileToDelete = nil
        }
        connection.cancel()
        onClose?()
        onClose = nil
    }

    // MARK: - receiving

    private func receive() {
        guard !stopReading, !closed else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 128 * 1024) { [weak self] data, _, isComplete, error in
            guard let self = self, !self.closed else { return }
            if let data = data, !data.isEmpty {
                self.consume(data)
            }
            if error != nil {
                if !self.stopReading {
                    self.close()
                }
                return
            }
            if isComplete {
                // A GET is answered without reading more, so a half-closed
                // request must not tear down the response we are streaming.
                if !self.stopReading {
                    self.close()
                }
                return
            }
            if !self.closed && !self.stopReading {
                self.receive()
            }
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        if !headersDone {
            guard let separator = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                if buffer.count > 64 * 1024 {
                    respondJSON(431, ["error": "headers too large"])
                }
                return
            }
            let head = buffer.subdata(in: 0..<separator.lowerBound)
            let body = buffer.subdata(in: separator.upperBound..<buffer.count)
            buffer.removeAll(keepingCapacity: true)
            guard parseHead(head) else {
                respondJSON(400, ["error": "bad request"])
                return
            }
            headersDone = true
            route()
            if !responded, !closed, contentLength > 0,
               let expect = headers["expect"], expect.lowercased().contains("100-continue") {
                connection.send(
                    content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),
                    contentContext: .defaultMessage,
                    isComplete: false,
                    completion: .contentProcessed { _ in }
                )
            }
            if !responded, !closed, !body.isEmpty {
                consumeBody(body)
            }
        } else {
            consumeBody(buffer)
            buffer.removeAll(keepingCapacity: true)
        }
    }

    private func parseHead(_ data: Data) -> Bool {
        guard let text = String(data: data, encoding: .utf8) else { return false }
        let lines = text.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return false }
        let parts = requestLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard parts.count >= 2 else { return false }
        method = String(parts[0]).uppercased()
        let target = String(parts[1])

        let parts2 = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        path = String(parts2.first ?? "").removingPercentEncoding ?? String(parts2.first ?? "")
        if parts2.count == 2 {
            let queryString = String(parts2[1])
            for pair in queryString.split(separator: "&") {
                let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                if kv.count == 2,
                   let key = String(kv[0]).removingPercentEncoding,
                   let value = String(kv[1]).removingPercentEncoding {
                    query[key] = value
                }
            }
        }

        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }
        contentLength = Int(headers["content-length"] ?? "0") ?? 0
        return true
    }

    // MARK: - routing

    private func route() {
        if method == "GET" || method == "HEAD" {
            stopReading = true
            guard server.isAuthorized(query) else {
                if path == "/" || path == "" || path == "/index.html" {
                    let html = WebPage.html.data(using: .utf8) ?? Data()
                    respond(200, "OK", [("Content-Type", "text/html; charset=utf-8")], body: html)
                } else {
                    respondJSON(403, ["error": "wrong code"])
                }
                return
            }
            switch path {
            case "/", "", "/index.html":
                let html = WebPage.html.data(using: .utf8) ?? Data()
                respond(200, "OK", [("Content-Type", "text/html; charset=utf-8")], body: html)
            case "/api/files":
                let files = server.listOutbox().map { file -> [String: Any] in
                    let rel = file.name
                    let dir = (rel as NSString).deletingLastPathComponent
                    return [
                        "name": rel,
                        "path": rel,
                        "dir": dir == "." ? "" : dir,
                        "size": Int(file.size),
                        "video": file.isVideo,
                        "image": file.isImage,
                        "audio": file.isAudio,
                    ]
                }
                respondJSON(200, ["files": files])
            case "/up-status":
                respondUploadStatus()
            case "/zip":
                serveZip()
            default:
                if path.hasPrefix("/f/") {
                    let name = String(path.dropFirst(3))
                    serveFile(name)
                } else {
                    respondJSON(404, ["error": "not found"])
                }
            }
            return
        }

        guard server.isAuthorized(query) else {
            respondOrDrain(403, ["error": "wrong code"])
            return
        }

        if method == "PUT", path.hasPrefix("/up/") {
            beginUpload(String(path.dropFirst(4)))
        } else if method == "PUT", path == "/up-chunk" {
            beginChunk()
        } else if method == "POST", path == "/text" {
            if contentLength <= 0 || contentLength > 2 * 1024 * 1024 {
                respondOrDrain(413, ["error": "invalid size"])
                return
            }

        } else {
            respondJSON(404, ["error": "not found"])
        }
    }

    private func consumeBody(_ data: Data) {
        guard !closed else { return }
        if discardBody {
            let remaining = max(0, contentLength - bodyRead)
            let take = min(data.count, remaining)
            if take > 0 {
                bodyRead += take
            }
            if bodyRead >= contentLength {
                discardBody = false
                if let pending = pendingResponse {
                    pendingResponse = nil
                    respondJSON(pending.status, pending.object)
                } else if !pendingCompletedName.isEmpty {
                    let doneName = pendingCompletedName
                    pendingCompletedName = ""
                    respondJSON(200, ["ok": true, "name": doneName, "received": chunkTotal])
                }
            }
            return
        }
        if let handle = uploadHandle {
            let remaining = max(0, contentLength - bodyRead)
            let take = min(data.count, remaining)
            if take > 0 {
                do {
                    try handle.write(contentsOf: data.prefix(take))
                } catch {
                    let ns = error as NSError
                    let noSpace = (ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError)
                        || (ns.domain == NSPOSIXErrorDomain && (ns.code == Int(ENOSPC) || ns.code == Int(EDQUOT)))
                    if noSpace {
                        failUpload(afterConsuming: take, status: 507, payload: ["error": "no space"])
                    } else {
                        failUpload(
                            afterConsuming: take,
                            status: 500,
                            payload: ["error": "cannot write", "detail": error.localizedDescription]
                        )
                    }
                    return
                }
                bodyRead += take
                let now = Date()
                if now.timeIntervalSince(lastProgressAt) > 0.2 || bodyRead >= contentLength {
                    lastProgressAt = now
                    let totalForUI = chunkTotal > 0 ? chunkTotal : contentLength
                    let receivedForUI = chunkOffset + bodyRead
                    server.deliverUploadProgress(
                        name: uploadName,
                        received: receivedForUI,
                        total: totalForUI
                    )
                }
            }
            if bodyRead >= contentLength {
                if chunkTotal > 0 {
                    finishChunk()
                } else {
                    finishUpload()
                }
            }
            return
        }
        if method == "POST", path == "/text" {
            let remaining = max(0, contentLength - bodyRead)
            let take = min(data.count, remaining)
            if take > 0 {
                textData.append(data.prefix(take))
                bodyRead += take
            }
            if bodyRead >= contentLength {
                let text = String(data: textData, encoding: .utf8) ?? ""
                textData.removeAll()
                server.deliverText(text)
                respondJSON(200, ["ok": true])
            }
        }
    }

    // MARK: - uploads

    private func beginUpload(_ rawName: String) {
        guard let components = Paths.sanitizedRelativeComponents(rawName), let baseName = components.last else {
            respondOrDrain(400, ["error": "bad name"])
            return
        }
        let name = Paths.sanitize(baseName)
        let directoryComponents = Array(components.dropLast())
        let available = LocalServer.availableCapacity()
        if available >= 0, contentLength > 0, Int64(contentLength) > available {
            respondOrDrain(507, ["error": "no space", "available": available, "needed": contentLength])
            return
        }
        let directory = Paths.directory(at: Paths.received, components: directoryComponents)
        let target = Paths.unique(in: directory, name: name)
        FileManager.default.createFile(atPath: target.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: target) else {
            respondOrDrain(500, ["error": "cannot write"])
            return
        }
        uploadHandle = handle
        uploadTarget = target
        let parts = directoryComponents + [target.lastPathComponent]
        uploadDisplayPath = parts.joined(separator: "/")
        uploadName = uploadDisplayPath
        if contentLength <= 0 {
            finishUpload()
        }
    }

    private func finishUpload() {
        try? uploadHandle?.close()
        uploadHandle = nil
        guard let target = uploadTarget else {
            respondJSON(400, ["error": "no upload"])
            return
        }
        uploadTarget = nil
        let display = uploadDisplayPath.isEmpty
            ? (Paths.relativeDisplay(of: target, in: Paths.received) ?? target.lastPathComponent)
            : uploadDisplayPath
        let file = TransferFile(url: target, displayPath: display)
        server.deliverUpload(file)
        respondJSON(200, ["ok": true, "name": display])
    }

    /// Cleans up a failed upload and replies only after the rest of the
    /// request body has been read, so browsers reliably receive the error
    /// response instead of a connection reset.
    private func failUpload(afterConsuming consumed: Int, status: Int, payload: [String: Any]) {
        try? uploadHandle?.close()
        uploadHandle = nil
        if let target = uploadTarget {
            try? FileManager.default.removeItem(at: target)
        }
        uploadTarget = nil
        if let part = chunkPart {
            try? FileManager.default.removeItem(at: part)
        }
        chunkPart = nil
        chunkTotal = 0
        bodyRead += consumed
        if bodyRead >= contentLength {
            discardBody = false
            respondJSON(status, payload)
            return
        }
        pendingResponse = (status, payload)
        discardBody = true
    }

    // MARK: resumable chunked uploads

    private func respondOrDrain(_ status: Int, _ object: [String: Any]) {
        if (method == "PUT" || method == "POST"), contentLength > 0 {
            pendingResponse = (status, object)
            discardBody = true
        } else {
            respondJSON(status, object)
        }
    }

    private func beginChunk() {
        guard let uid = query["uid"], uid.range(of: "^[A-Za-z0-9_-]{6,64}$", options: .regularExpression) != nil,
              let rawName = query["name"], !rawName.isEmpty, rawName.count <= 512,
              let offsetText = query["offset"], let offset = Int(offsetText), offset >= 0,
              let totalText = query["total"], let total = Int(totalText), total > 0, offset <= total else {
            respondOrDrain(400, ["error": "bad chunk"])
            return
        }
        if let doneName = server.completedChunkName(uid) {
            // The final chunk may have been saved already and only its reply
            // lost: swallow the retried body, then confirm the saved name.
            uploadName = Paths.sanitize(rawName)
            chunkTotal = total
            if contentLength > 0 {
                pendingCompletedName = doneName
                discardBody = true
            } else {
                respondJSON(200, ["ok": true, "name": doneName, "received": total])
            }
            return
        }
        guard contentLength > 0, contentLength <= 32 * 1024 * 1024, offset + contentLength <= total else {
            respondOrDrain(400, ["error": "bad chunk size"])
            return
        }
        let part = LocalServer.partURL(uid: uid)
        let existing = ((try? FileManager.default.attributesOfItem(atPath: part.path)[.size] as? NSNumber)?.intValue) ?? 0
        if offset > existing {
            respondOrDrain(409, ["error": "offset gap", "received": existing])
            return
        }
        let needed = Int64(max(0, total - existing))
        let available = LocalServer.availableCapacity()
        if available >= 0, needed > available {
            // Free the partial file so the space can be reused after the
            // user clears room; the next attempt starts with a fresh uid.
            try? FileManager.default.removeItem(at: part)
            respondOrDrain(507, ["error": "no space", "available": available, "needed": needed])
            return
        }
        if !FileManager.default.fileExists(atPath: part.path) {
            guard FileManager.default.createFile(atPath: part.path, contents: nil) else {
                respondOrDrain(500, ["error": "cannot create"])
                return
            }
        }
        guard let handle = try? FileHandle(forWritingTo: part) else {
            respondOrDrain(500, ["error": "cannot write"])
            return
        }
        do {
            try handle.seek(toOffset: UInt64(offset))
        } catch {
            try? handle.close()
            respondOrDrain(500, ["error": "cannot seek", "detail": error.localizedDescription])
            return
        }
        let relRaw = query["path"] ?? ""
        var relDir: [String] = []
        if !relRaw.isEmpty {
            guard let parsed = Paths.sanitizedRelativeComponents(relRaw) else {
                try? handle.close()
                respondOrDrain(400, ["error": "bad chunk"])
                return
            }
            relDir = parsed
        }
        uploadHandle = handle
        chunkPart = part
        chunkUID = uid
        chunkName = rawName
        chunkRelDir = relDir
        let displayParts = relDir + [Paths.sanitize(rawName)]
        uploadName = displayParts.joined(separator: "/")
        chunkOffset = offset
        chunkTotal = total
    }

    private func finishChunk() {
        try? uploadHandle?.close()
        uploadHandle = nil
        guard let part = chunkPart, chunkTotal > 0 else {
            respondJSON(400, ["error": "no chunk"])
            return
        }
        chunkPart = nil
        let attrs = try? FileManager.default.attributesOfItem(atPath: part.path)
        let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        if size >= chunkTotal {
            let safe = Paths.sanitize(chunkName)
            let directory = Paths.directory(at: Paths.received, components: chunkRelDir)
            let target = Paths.unique(in: directory, name: safe)
            do {
                try FileManager.default.moveItem(at: part, to: target)
            } catch {
                do {
                    try FileManager.default.copyItem(at: part, to: target)
                    try? FileManager.default.removeItem(at: part)
                } catch let copyError {
                    respondJSON(500, [
                        "error": "cannot save",
                        "detail": "\(error.localizedDescription) / \(copyError.localizedDescription)",
                    ])
                    return
                }
            }
            let displayParts = chunkRelDir + [target.lastPathComponent]
            let display = displayParts.joined(separator: "/")
            server.rememberCompletedChunk(chunkUID, name: display)
            let file = TransferFile(url: target, displayPath: display)
            server.deliverUpload(file)
            respondJSON(200, ["ok": true, "name": display, "received": chunkTotal])
        } else {
            respondJSON(200, ["ok": true, "received": size])
        }
    }

    private func respondUploadStatus() {
        guard let uid = query["uid"],
              uid.range(of: "^[A-Za-z0-9_-]{6,64}$", options: .regularExpression) != nil else {
            respondJSON(400, ["error": "bad uid"])
            return
        }
        if let done = server.completedChunkName(uid) {
            let total = query["total"].flatMap { Int($0) } ?? 0
            respondJSON(200, ["ok": true, "done": true, "name": done, "received": total])
            return
        }
        let part = LocalServer.partURL(uid: uid)
        let size = ((try? FileManager.default.attributesOfItem(atPath: part.path)[.size] as? NSNumber)?.intValue) ?? 0
        let total = query["total"].flatMap { Int($0) } ?? 0
        let done = total > 0 && size >= total
        respondJSON(200, ["ok": true, "done": done, "received": size])
    }

    // MARK: - file streaming

    private func serveFile(_ rawName: String) {
        guard let url = server.resolveFile(rawName) else {
            respondJSON(404, ["error": "not found"])
            return
        }
        let forceDownload = query["dl"] == "1"
        serveLocal(url: url, downloadName: url.lastPathComponent, forceDownload: forceDownload)
    }

    private func serveZip() {
        let rawDir = query["dir"] ?? ""
        var dirComponents: [String] = []
        if !rawDir.isEmpty {
            guard let parsed = Paths.sanitizedRelativeComponents(rawDir) else {
                respondJSON(400, ["error": "bad dir"])
                return
            }
            dirComponents = parsed
        }
        var items: [URL] = []
        var zipName = "Tayyer-Files.zip"
        if dirComponents.isEmpty {
            let base = Paths.outbox
            items = ((try? FileManager.default.contentsOfDirectory(
                at: base,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )) ?? []).filter { !$0.lastPathComponent.hasPrefix(".") }
            if items.isEmpty {
                respondJSON(404, ["error": "empty"])
                return
            }
        } else {
            var folder = Paths.outbox
            for component in dirComponents {
                folder.appendPathComponent(component)
            }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else {
                respondJSON(404, ["error": "not found"])
                return
            }
            items = [folder]
            zipName = folder.lastPathComponent + ".zip"
        }
        let temp = FileManager.default.temporaryDirectory
            .appendingPathComponent("tayyer-zip-\(UUID().uuidString).zip")
        do {
            try ZipWriter.zip(items: items, to: temp, password: nil)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            respondJSON(500, ["error": "cannot zip", "detail": error.localizedDescription])
            return
        }
        tempFileToDelete = temp
        serveLocal(url: temp, downloadName: zipName, forceDownload: true)
    }

    private func serveLocal(url: URL, downloadName: String, forceDownload: Bool) {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        let size = values?.fileSize ?? 0
        guard size > 0 else {
            respondJSON(404, ["error": "empty file"])
            return
        }

        var start = 0
        var end = size - 1
        var partial = false
        var unsatisfiable = false
        if let range = headers["range"], range.hasPrefix("bytes=") {
            let spec = String(range.dropFirst("bytes=".count))
            let sides = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            if sides.count == 2 {
                let first = String(sides[0])
                let last = String(sides[1])
                if !first.isEmpty, let value = Int(first), value >= 0 {
                    if value >= size {
                        unsatisfiable = true
                    } else {
                        start = value
                        if !last.isEmpty, let lastValue = Int(last), lastValue >= 0 {
                            end = min(lastValue, size - 1)
                        }
                        partial = true
                    }
                } else if first.isEmpty, let suffix = Int(last), suffix > 0 {
                    start = max(0, size - suffix)
                    partial = true
                }
            }
        }
        guard !unsatisfiable, start <= end else {
            respond(416, "Range Not Satisfiable",
                    [("Content-Range", "bytes */\(size)")],
                    body: Data())
            return
        }

        let length = end - start + 1
        let mime = Mime.type(for: url.pathExtension)
        var head = "HTTP/1.1 \(partial ? "206 Partial Content" : "200 OK")\r\n"
        head += "Content-Type: \(mime)\r\n"
        head += "Content-Length: \(length)\r\n"
        head += "Accept-Ranges: bytes\r\n"
        if partial {
            head += "Content-Range: bytes \(start)-\(end)/\(size)\r\n"
        }
        if forceDownload {
            let encoded = downloadName
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "file"
            head += "Content-Disposition: attachment; filename*=UTF-8''\(encoded)\r\n"
        }
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"

        responded = true
        stopReading = true
        let headOnly = method == "HEAD"
        connection.send(content: Data(head.utf8), contentContext: .defaultMessage, isComplete: headOnly,
                        completion: .contentProcessed { [weak self] error in
            guard let self = self else { return }
            if error != nil {
                self.close()
                return
            }
            if headOnly {
                self.server.queue.asyncAfter(deadline: .now() + 0.2) {
                    self.close()
                }
                return
            }
            self.stream(url: url, start: start, remaining: length)
        })
    }

    private func stream(url: URL, start: Int, remaining: Int) {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            close()
            return
        }
        do {
            try handle.seek(toOffset: UInt64(start))
        } catch {
            try? handle.close()
            close()
            return
        }
        streamHandle = handle
        sendChunk(handle: handle, remaining: remaining)
    }

    private func sendChunk(handle: FileHandle, remaining: Int) {
        guard !closed else { return }
        guard remaining > 0 else {
            close()
            return
        }
        let wanted = min(remaining, 256 * 1024)
        guard let chunk = try? handle.read(upToCount: wanted), !chunk.isEmpty else {
            close()
            return
        }
        let isLast = chunk.count >= remaining
        connection.send(
            content: chunk,
            contentContext: .defaultMessage,
            isComplete: isLast,
            completion: .contentProcessed { [weak self] error in
                guard let self = self, !self.closed else { return }
                if error != nil {
                    self.close()
                    return
                }
                if isLast {
                    try? self.streamHandle?.close()
                    self.streamHandle = nil
                    // Let the transport flush the final bytes before tearing
                    // the socket down; an immediate cancel can reset the
                    // stream and make browsers report a failed download.
                    self.server.queue.asyncAfter(deadline: .now() + 0.25) {
                        self.close()
                    }
                } else {
                    self.sendChunk(handle: handle, remaining: remaining - chunk.count)
                }
            }
        )
    }

    // MARK: - responses

    private func respondJSON(_ status: Int, _ object: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        respond(status, Self.reason(status), [("Content-Type", "application/json; charset=utf-8")], body: data)
    }

    private func respond(_ status: Int, _ reason: String, _ headers: [(String, String)], body: Data) {
        guard !responded else { return }
        responded = true
        stopReading = true
        var head = "HTTP/1.1 \(status) \(reason)\r\n"
        for (key, value) in headers {
            head += "\(key): \(value)\r\n"
        }
        head += "Content-Length: \(body.count)\r\n"
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"
        var packet = Data(head.utf8)
        packet.append(body)
        connection.send(content: packet, contentContext: .defaultMessage, isComplete: true,
                        completion: .contentProcessed { [weak self] _ in
            guard let self = self else { return }
            self.server.queue.asyncAfter(deadline: .now() + 0.2) {
                self.close()
            }
        })
    }

    private static func reason(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 400: return "Bad Request"
        case 403: return "Forbidden"
        case 404: return "Not Found"
        case 405: return "Method Not Allowed"
        case 413: return "Payload Too Large"
        case 416: return "Range Not Satisfiable"
        case 431: return "Request Header Fields Too Large"
        case 500: return "Internal Server Error"
        case 507: return "Insufficient Storage"
        default: return "Error"
        }
    }
}

enum Mime {
    static func type(for ext: String) -> String {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        case "avi": return "video/x-msvideo"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "pdf": return "application/pdf"
        case "zip": return "application/zip"
        case "txt": return "text/plain; charset=utf-8"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}
