import Foundation
import Network
import UIKit

/// Small HTTP server that turns the iPhone into a web page any device on the
/// same Wi-Fi can open. No app, no account, no cable.
final class LocalServer {
    let queue = DispatchQueue(label: "tayyer.server")

    private var listener: NWListener?
    private var connections: [ObjectIdentifier: HTTPConnection] = [:]
    private(set) var port: UInt16 = 8787
    private(set) var pin: String = ""
    private(set) var isListening = false

    var onUpload: ((TransferFile) -> Void)?
    var onUploadProgress: ((String, Int, Int) -> Void)?
    var onText: ((String) -> Void)?

    func start(pin: String, completion: @escaping (UInt16?) -> Void) {
        stop()
        self.pin = pin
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
        let safe = Paths.sanitize(name)
        for directory in [Paths.outbox, Paths.inbox] {
            let url = directory.appendingPathComponent(safe)
            if FileManager.default.fileExists(atPath: url.path) {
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
        try? streamHandle?.close()
        streamHandle = nil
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
            if let expect = headers["expect"], expect.lowercased().contains("100-continue") {
                connection.send(
                    content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8),
                    contentContext: .defaultMessage,
                    isComplete: false,
                    completion: .contentProcessed { _ in }
                )
            }
            route()
            if !closed, !body.isEmpty {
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
                    [
                        "name": file.name,
                        "size": Int(file.size),
                        "video": file.isVideo,
                        "image": file.isImage,
                        "audio": file.isAudio,
                    ]
                }
                respondJSON(200, ["files": files])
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
            respondJSON(403, ["error": "wrong code"])
            return
        }

        if method == "PUT", path.hasPrefix("/up/") {
            beginUpload(String(path.dropFirst(4)))
        } else if method == "POST", path == "/text" {
            if contentLength <= 0 || contentLength > 2 * 1024 * 1024 {
                respondJSON(413, ["error": "invalid size"])
                return
            }

        } else {
            respondJSON(404, ["error": "not found"])
        }
    }

    private func consumeBody(_ data: Data) {
        guard !closed else { return }
        if let handle = uploadHandle {
            let remaining = max(0, contentLength - bodyRead)
            let take = min(data.count, remaining)
            if take > 0 {
                try? handle.write(contentsOf: data.prefix(take))
                bodyRead += take
                let now = Date()
                if now.timeIntervalSince(lastProgressAt) > 0.2 || bodyRead >= contentLength {
                    lastProgressAt = now
                    server.deliverUploadProgress(
                        name: uploadName,
                        received: bodyRead,
                        total: contentLength
                    )
                }
            }
            if bodyRead >= contentLength {
                finishUpload()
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
        let name = Paths.sanitize(rawName)
        guard !name.isEmpty else {
            respondJSON(400, ["error": "bad name"])
            return
        }
        let target = Paths.unique(in: Paths.inbox, name: name)
        FileManager.default.createFile(atPath: target.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: target) else {
            respondJSON(500, ["error": "cannot write"])
            return
        }
        uploadHandle = handle
        uploadTarget = target
        uploadName = name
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
        let file = TransferFile(url: target)
        server.deliverUpload(file)
        respondJSON(200, ["ok": true, "name": target.lastPathComponent])
    }

    // MARK: - file streaming

    private func serveFile(_ rawName: String) {
        guard let url = server.resolveFile(rawName) else {
            respondJSON(404, ["error": "not found"])
            return
        }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        let size = values?.fileSize ?? 0
        guard size > 0 else {
            respondJSON(404, ["error": "empty file"])
            return
        }

        var start = 0
        var end = size - 1
        var partial = false
        if let range = headers["range"], range.hasPrefix("bytes=") {
            let spec = String(range.dropFirst("bytes=".count))
            let sides = spec.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            if sides.count == 2 {
                if !sides[0].isEmpty, let value = Int(sides[0]), value >= 0, value < size {
                    start = value
                    if !sides[1].isEmpty, let last = Int(sides[1]) {
                        end = min(last, size - 1)
                    }
                    partial = true
                } else if sides[0].isEmpty, let suffix = Int(sides[1]) {
                    start = max(0, size - suffix)
                    partial = true
                }
            }
        }
        guard start <= end else {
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
        if let dl = query["dl"], dl == "1" {
            let encoded = url.lastPathComponent
                .addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "file"
            head += "Content-Disposition: attachment; filename*=UTF-8''\(encoded)\r\n"
        }
        head += "Cache-Control: no-store\r\n"
        head += "Connection: close\r\n\r\n"

        responded = true
        stopReading = true
        connection.send(content: Data(head.utf8), contentContext: .defaultMessage, isComplete: false,
                        completion: .contentProcessed { [weak self] error in
            guard let self = self else { return }
            if error != nil {
                self.close()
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
        connection.send(content: packet, contentContext: .finalMessage, isComplete: true,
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
