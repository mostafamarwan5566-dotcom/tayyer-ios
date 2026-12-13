import Foundation
import SwiftUI
import UIKit

struct IncomingTransfer: Equatable {
    let name: String
    let received: Int
    let total: Int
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

    let server = LocalServer()
    private var wantsServer = false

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
        inbox = Paths.files(in: Paths.inbox)
    }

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

    func add(urls: [URL]) {
        for url in urls {
            importFile(url)
        }
        refresh()
    }

    func importFile(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let name = url.lastPathComponent.isEmpty ? "ملف" : url.lastPathComponent
        let target = Paths.unique(in: Paths.outbox, name: name)
        try? FileManager.default.copyItem(at: url, to: target)
    }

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
