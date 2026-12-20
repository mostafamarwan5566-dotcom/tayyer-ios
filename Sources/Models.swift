import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import CoreTransferable

struct TransferFile: Identifiable, Hashable {
    let url: URL
    var displayPath: String? = nil

    var id: String { url.path }
    var name: String { displayPath ?? url.lastPathComponent }
    var ext: String { url.pathExtension.lowercased() }

    var size: Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var isVideo: Bool {
        ["mp4", "mov", "m4v", "mkv", "webm", "avi"].contains(ext)
    }

    var isImage: Bool {
        ["jpg", "jpeg", "png", "gif", "webp", "heic", "heif"].contains(ext)
    }

    var isAudio: Bool {
        ["mp3", "m4a", "wav", "aac", "ogg"].contains(ext)
    }

    var icon: String {
        if isVideo { return "film" }
        if isImage { return "photo" }
        if isAudio { return "waveform" }
        if ext == "pdf" { return "doc.richtext" }
        if ["zip", "rar", "7z"].contains(ext) { return "archivebox" }
        return "doc"
    }
}

enum Paths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var outbox: URL { directory("Outbox") }

    /// Writable folder for files sent from the browser. The system's
    /// Documents/Inbox is read-only for apps (only iOS may deliver files
    /// there), so browser uploads must land elsewhere.
    static var received: URL { directory("Received") }

    /// System-delivered files (shared into Tayyer from other apps).
    static var inbox: URL { directory("Inbox") }

    static func directory(_ name: String) -> URL {
        let url = documents.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func files(in directory: URL) -> [TransferFile] {
        let base = directory.standardizedFileURL
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .isDirectoryKey]
        guard let enumerator = FileManager.default.enumerator(
            at: base,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var found: [TransferFile] = []
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if name.hasPrefix(".") { continue }
            let values = try? url.resourceValues(forKeys: Set(keys))
            if values?.isDirectory == true { continue }
            if values?.isRegularFile == false { continue }
            let display = relativeDisplay(of: url, in: base) ?? url.lastPathComponent
            found.append(TransferFile(url: url, displayPath: display))
        }
        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func relativeDisplay(of url: URL, in base: URL) -> String? {
        let basePath = base.standardizedFileURL.path
        let full = url.standardizedFileURL.path
        guard full.hasPrefix(basePath + "/") else { return nil }
        return String(full.dropFirst(basePath.count + 1))
    }

    /// Splits a browser-supplied relative path (`folder/sub/file.bin`) into
    /// sanitized, traversal-free components.
    static func sanitizedRelativeComponents(_ raw: String) -> [String]? {
        let unified = raw.replacingOccurrences(of: "\\", with: "/")
        let pieces = unified.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard !pieces.isEmpty, pieces.count <= 32 else { return nil }
        var components: [String] = []
        for piece in pieces {
            let trimmed = piece.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "." || trimmed == ".." { return nil }
            var clean = trimmed
            clean = clean.replacingOccurrences(of: "/", with: "_")
            clean = clean.replacingOccurrences(of: "\\", with: "_")
            clean = clean.replacingOccurrences(of: ":", with: "_")
            clean = clean.replacingOccurrences(of: "..", with: "_")
            if clean.isEmpty || clean == "." { return nil }
            components.append(String(clean.prefix(140)))
        }
        return components
    }

    static func directory(at base: URL, components: [String]) -> URL {
        var url = base
        for component in components {
            url.appendPathComponent(component, isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func sanitize(_ raw: String) -> String {
        var name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        name = name.replacingOccurrences(of: "/", with: "_")
        name = name.replacingOccurrences(of: "\\", with: "_")
        name = name.replacingOccurrences(of: "..", with: "_")
        name = name.replacingOccurrences(of: ":", with: "_")
        if let decoded = name.removingPercentEncoding, !decoded.isEmpty {
            name = decoded
        }
        if name.isEmpty {
            name = "ملف-\(Int(Date().timeIntervalSince1970)).bin"
        }
        let trimmed = String(name.prefix(140))
        return trimmed.isEmpty ? "ملف-\(Int(Date().timeIntervalSince1970)).bin" : trimmed
    }

    static func unique(in directory: URL, name: String) -> URL {
        let safe = sanitize(name)
        let base = (safe as NSString).deletingPathExtension
        let ext = (safe as NSString).pathExtension
        var candidate = directory.appendingPathComponent(safe)
        var index = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            let next = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            candidate = directory.appendingPathComponent(next)
            index += 1
        }
        return candidate
    }
}

/// Jumps into the Files app at a specific folder (`shareddocuments://`).
enum FilesApp {
    static func openFolder(_ folder: URL, completion: @escaping (Bool) -> Void) {
        var components = URLComponents(url: folder, resolvingAgainstBaseURL: false)
        components?.scheme = "shareddocuments"
        guard let url = components?.url else {
            completion(false)
            return
        }
        UIApplication.shared.open(url, options: [:]) { success in
            completion(success)
        }
    }
}

struct PreviewTarget: Identifiable {
    let id = UUID()
    let url: URL
}

struct ShareTarget: Identifiable {
    let id = UUID()
    let url: URL
}

// MARK: - Photos import

struct ImportedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            ImportedMovie(url: try copyToTemporary(received.file, fallbackExt: "mov"))
        }
    }
}

struct ImportedImage: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .image) { image in
            SentTransferredFile(image.url)
        } importing: { received in
            ImportedImage(url: try copyToTemporary(received.file, fallbackExt: "jpg"))
        }
    }
}

private func copyToTemporary(_ url: URL, fallbackExt: String) throws -> URL {
    let ext = url.pathExtension.isEmpty ? fallbackExt : url.pathExtension
    let target = FileManager.default.temporaryDirectory
        .appendingPathComponent("tayyer-\(UUID().uuidString).\(ext)")
    try FileManager.default.copyItem(at: url, to: target)
    return target
}
