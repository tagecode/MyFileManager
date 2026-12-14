import CryptoKit
import Foundation

/// Identifies one cached thumbnail. A change to the file's modification date
/// or the requested pixel size produces a different cache entry.
public struct ThumbnailKey: Hashable, Sendable {
    public let cacheKey: String
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(url: URL, modified: Date?, pointSize: CGSize, scale: CGFloat) {
        let effectiveScale = max(scale, 1)
        pixelWidth = max(1, Int((pointSize.width * effectiveScale).rounded(.up)))
        pixelHeight = max(1, Int((pointSize.height * effectiveScale).rounded(.up)))
        let path = url.standardizedFileURL.path
        let timestamp = modified.map { String($0.timeIntervalSince1970) } ?? "0"
        let raw = "\(path)|\(timestamp)|\(pixelWidth)x\(pixelHeight)"
        cacheKey = SHA256.hash(data: Data(raw.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    public var fileName: String { cacheKey + ".png" }
}
