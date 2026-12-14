import AppKit
import MyFileManagerKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Generates and caches QuickLook thumbnails off the main thread. The list
/// requests 16 pt thumbnails and the inspector 64 pt; generated PNGs are kept
/// in a bounded disk cache so reopening a folder does not ask QuickLook again.
@MainActor
final class ThumbnailService {
    static let shared = ThumbnailService()

    private final class RequestBox: @unchecked Sendable {
        nonisolated(unsafe) let request: QLThumbnailGenerator.Request
        init(_ request: QLThumbnailGenerator.Request) {
            self.request = request
        }
    }

    private let cache = NSCache<NSString, NSImage>()
    private let cacheDirectory: URL
    private let fileManager = FileManager.default
    private var writesSinceTrim = 0

    private init() {
        cache.countLimit = 800
        cache.totalCostLimit = 64 * 1024 * 1024
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        cacheDirectory = base
            .appendingPathComponent("MyFileManager", isDirectory: true)
            .appendingPathComponent("Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    /// Images, videos, PDFs and Office documents get real previews; other
    /// files keep their system icon.
    static func isEligible(_ item: FileItem) -> Bool {
        guard !item.isDirectory else { return false }
        let extensionName = item.url.pathExtension
        guard !extensionName.isEmpty,
              let type = UTType(filenameExtension: extensionName) else { return false }
        if type.conforms(to: .image)
            || type.conforms(to: .movie)
            || type.conforms(to: .pdf)
            || type.conforms(to: .spreadsheet)
            || type.conforms(to: .presentation) {
            return true
        }
        let office = ["doc", "docx", "docm", "rtf", "odt", "pages",
                      "xls", "xlsx", "xlsm", "numbers", "ppt", "pptx", "key"]
        return office.contains(extensionName.lowercased())
    }

    /// Returns a cached thumbnail immediately, or waits for QuickLook to
    /// generate one. Returns nil when generation is unavailable or cancelled.
    func thumbnail(for item: FileItem, pointSize: CGSize, scale: CGFloat) async -> NSImage? {
        guard Self.isEligible(item) else { return nil }
        let key = ThumbnailKey(url: item.url, modified: item.modified, pointSize: pointSize, scale: scale)
        if let cached = cache.object(forKey: key.cacheKey as NSString) {
            return cached
        }
        let diskURL = cacheDirectory.appendingPathComponent(key.fileName)
        if let data = try? Data(contentsOf: diskURL, options: .mappedIfSafe),
           let image = NSImage(data: data) {
            cache.setObject(image, forKey: key.cacheKey as NSString, cost: key.pixelWidth * key.pixelHeight * 4)
            return image
        }
        if Task.isCancelled { return nil }

        let request = QLThumbnailGenerator.Request(
            fileAt: item.url,
            size: pointSize,
            scale: max(scale, 1),
            representationTypes: .thumbnail
        )
        let box = RequestBox(request)
        let temporary = cacheDirectory.appendingPathComponent("pending-\(UUID().uuidString).png")
        let data: Data? = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Data?, Never>) in
                QLThumbnailGenerator.shared.saveBestRepresentation(
                    for: box.request,
                    to: temporary,
                    as: .png
                ) { error in
                    let result: Data? = error == nil ? try? Data(contentsOf: temporary) : nil
                    try? FileManager.default.removeItem(at: temporary)
                    continuation.resume(returning: result)
                }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(box.request)
        }
        if Task.isCancelled { return nil }
        guard let data, let image = NSImage(data: data) else { return nil }
        try? data.write(to: diskURL, options: .atomic)
        cache.setObject(image, forKey: key.cacheKey as NSString, cost: key.pixelWidth * key.pixelHeight * 4)
        trimCacheIfNeeded()
        return image
    }

    private func trimCacheIfNeeded() {
        writesSinceTrim += 1
        guard writesSinceTrim % 128 == 0 else { return }
        let directory = cacheDirectory
        Task.detached(priority: .utility) {
            let fileManager = FileManager.default
            let keys: Set<URLResourceKey> = [.contentModificationDateKey]
            guard let files = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            ) else { return }
            let now = Date()
            var dated: [(URL, Date)] = []
            for file in files {
                let date = (try? file.resourceValues(forKeys: keys).contentModificationDate) ?? now
                if now.timeIntervalSince(date) > 7 * 24 * 60 * 60 {
                    try? fileManager.removeItem(at: file)
                } else {
                    dated.append((file, date))
                }
            }
            if dated.count > 3_000 {
                let excess = dated.count - 2_000
                for (file, _) in dated.sorted(by: { $0.1 < $1.1 }).prefix(excess) {
                    try? fileManager.removeItem(at: file)
                }
            }
        }
    }
}
