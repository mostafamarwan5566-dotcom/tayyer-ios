import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import UIKit

enum NetworkInfo {
    /// The iPhone's address on the Wi-Fi network (en0), used in the QR code.
    static func wifiAddress() -> String? {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let start = pointer else { return nil }
        defer { freeifaddrs(start) }

        var preferred: String?
        var fallback: String?
        var node: UnsafeMutablePointer<ifaddrs>? = start

        while let current = node {
            let entry = current.pointee
            if let address = entry.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(
                    address,
                    socklen_t(address.pointee.sa_len),
                    &host,
                    socklen_t(host.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                ) == 0 {
                    let ip = String(cString: host)
                    if !ip.hasPrefix("127.") {
                        let name = String(cString: entry.ifa_name)
                        if name == "en0", preferred == nil {
                            preferred = ip
                        }
                        if fallback == nil {
                            fallback = ip
                        }
                    }
                }
            }
            node = entry.ifa_next
        }

        return preferred ?? fallback
    }

    static func qrCode(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        let context = CIContext()
        guard let image = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: image)
    }
}
