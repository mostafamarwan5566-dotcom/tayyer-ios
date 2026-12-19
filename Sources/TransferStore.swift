import Foundation
import SwiftUI
import UIKit

struct IncomingTransfer: Equatable {
    let name: String
    let received: Int
    let total: Int
}

struct ImportTaskState: Equatable {
    var name: String
    var index: Int
    var total: Int
    var fileReceived: Int64
    var fileBytes: Int64
    var overallReceived: Int64
    var overallBytes: Int64
    var preparing: Bool

    var ratio: Double {
        overallBytes > 0 ? min(1, Double(overallReceived) / Double(overallBytes)) : 0
    }
}

final class TransferStore: ObservableObject {
    @Published private(set) var outbox: [TransferFile] = []
    @Published private(set) var inbox: [TransferFile] = []
    @Published var clipboardText = ""
    @Published var isRunning = false
    @Published var pin = ""
    @Published var port: UInt16 = 8787
    @Published var errorMessage: String?
    @Published var incoming: IncomingTransfer?
    @Published var importing: ImportTaskState?

    let server = LocalServer()
    private var wantsServer = false
    private let importQueue = DispatchQueue(label: "tayyer.import", qos: .userInitiated)

    init() {
        server.onUpload = { [weak self] _ in
            self?.incoming = nil
            self?.refresh()
        }
        server.onUploadProgress = { [weak self] name, received, total in
            guard let self = self, total > 0 else { return }
            self.incoming = IncomingTransfer(name: name, received: received, total: total)
        }
        server.onText = { [weak self] text in
            guard let self = self else { return }
            self.clipboardText = text
            UIPasteboard.general.string = text
        }
        refresh()
    }

    var address: String? {
        NetworkInfo.wifiAddress()
    }

    var url: String? {
        guard isRunning, let address = address else { return nil }
        return "http://\(address):\(port)/?k=\(pin)"
    }

    func refresh() {
        outbox = Paths.files(in: Paths.outbox)
        let uploaded = Paths.files(in: Paths.received)
        let shared = Paths.files(in: Paths.inbox)
        inbox = (uploaded + shared).sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    // MARK: server

    func start() {
        guard !isRunning else { return }
        wantsServer = true
        pin = String(format: "%04d", Int.random(in: 0...9999))
        server.start(pin: pin) { [weak self] port in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let port = port {
                    self.port = port
                    self.isRunning = true
                    self.errorMessage = nil
                    UIApplication.shared.isIdleTimerDisabled = true
                    ServerKeepAlive.shared.start()
                } else {
                    self.errorMessage = "مش قادر أشغّل السيرفر. اتأكد إن الواي فاي شغال وجرّب تانى."
                }
            }
        }
    }

    func stop() {
        wantsServer = false
        isRunning = false
        server.stop()
        ServerKeepAlive.shared.stop()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func handleBackground() {
        // The silent audio session keeps the listener alive in the background.
    }

    func handleForeground() {
        guard wantsServer, isRunning, !server.isListening else { return }
        server.resume { [weak self] bound in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if bound {
                    self.errorMessage = nil
                } else {
                    self.errorMessage = "السيرفر وقف. اقفله وشغّله تانى من الزرار."
                    self.isRunning = false
                    UIApplication.shared.isIdleTimerDisabled = false
                    ServerKeepAlive.shared.stop()
                }
            }
        }
    }

    // MARK: importing (phone -> computer)

    /// Shown while Photos is still preparing iCloud items, before files exist.
    func beginPreparing(name: String, index: Int, total: Int) {
        importing = ImportTaskState(
            name: name,
            index: index,
            total: total,
            fileReceived: 0,
            fileBytes: 0,
            overallReceived: 0,
            overallBytes: 0,
            preparing: true
        )
    }

    func finishPreparing() {
        if importing?.preparing == true {
            importing = nil
        }
    }

    /// Copies every selected item at once (up to three disks at a time) and
    /// reports one smooth progress bar across the whole batch.
    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let total = urls.count
        let firstName = Self.displayName(urls[0])
        importing = ImportTaskState(
            name: firstName,
            index: 1,
            total: total,
            fileReceived: 0,
            fileBytes: Self.fileSize(urls[0]),
            overallReceived: 0,
            overallBytes: 0,
            preparing: false
        )

        importQueue.async { [weak self] in
            guard let self = self else { return }
            let sizes = urls.map { Self.fileSize($0) }
            let overallTotal = sizes.reduce(0, +)
            var received = [Int64](repeating: 0, count: total)
            let lock = NSLock()

            DispatchQueue.main.async {
                if var state = self.importing {
                    state.overallBytes = overallTotal
                    self.importing = state
                }
            }

            let group = DispatchGroup()
            let semaphore = DispatchSemaphore(value: 3)

            for (index, url) in urls.enumerated() {
                semaphore.wait()
                group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    let scoped = url.startAccessingSecurityScopedResource()
                    let name = Self.displayName(url)
                    let size = sizes[index]
                    DispatchQueue.main.async {
                        if var state = self.importing {
                            state.name = name
                            state.index = index + 1
                            state.fileBytes = size
                            state.fileReceived = 0
                            self.importing = state
                        }
                    }

                    let target = Paths.unique(in: Paths.outbox, name: name)
                    do {
                        try Self.copyFile(from: url, to: target) { copied in
                            lock.lock()
                            received[index] = copied
                            let sum = received.reduce(0, +)
                            lock.unlock()
                            DispatchQueue.main.async {
                                if var state = self.importing {
                                    state.name = name
                                    state.index = index + 1
                                    state.fileReceived = copied
                                    state.overallReceived = sum
                                    self.importing = state
                                }
                            }
                        }
                    } catch {
                        try? FileManager.default.removeItem(at: target)
                    }

                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                    semaphore.signal()
                    group.leave()
                }
            }

            group.wait()
            DispatchQueue.main.async {
                self.importing = nil
                self.refresh()
            }
        }
    }

    // Kept for the file importer call site.
    func add(urls: [URL]) {
        importFiles(urls)
    }

    private static func displayName(_ url: URL) -> String {
        let name = url.lastPathComponent
        return name.isEmpty ? "ملف" : name
    }

    private static func fileSize(_ url: URL) -> Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    private static func copyFile(
        from source: URL,
        to target: URL,
        progress: @escaping (Int64) -> Void
    ) throws {
        guard let input = InputStream(url: source),
              let output = OutputStream(url: target, append: false) else {
            throw NSError(domain: "Tayyer", code: 1)
        }
        input.open()
        output.open()
        defer {
            input.close()
            output.close()
        }
        let bufferSize = 256 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        var copied: Int64 = 0
        var reported: Int64 = 0
        while true {
            let read = input.read(buffer, maxLength: bufferSize)
            if read < 0 {
                throw input.streamError ?? NSError(domain: "Tayyer", code: 2)
            }
            if read == 0 { break }
            var written = 0
            while written < read {
                let count = output.write(buffer.advanced(by: written), maxLength: read - written)
                if count <= 0 {
                    throw output.streamError ?? NSError(domain: "Tayyer", code: 3)
                }
                written += count
            }
            copied += Int64(read)
            if copied - reported >= 256 * 1024 {
                reported = copied
                progress(copied)
            }
        }
        progress(copied)
    }

    // MARK: files

    func removeFromOutbox(_ file: TransferFile) {
        try? FileManager.default.removeItem(at: file.url)
        refresh()
    }

    func removeFromInbox(_ file: TransferFile) {
        try? FileManager.default.removeItem(at: file.url)
        refresh()
    }

    func clearInbox() {
        for file in inbox {
            try? FileManager.default.removeItem(at: file.url)
        }
        refresh()
    }

    func copyClipboardText() {
        UIPasteboard.general.string = clipboardText
    }

    func dismissClipboard() {
        clipboardText = ""
    }
}
