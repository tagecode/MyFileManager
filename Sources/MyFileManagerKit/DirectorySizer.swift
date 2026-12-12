import Foundation

/// Sums allocated file sizes under a directory. Folder sizes are expensive,
/// so callers should request them lazily for visible rows and cache the result.
public enum DirectorySizer {
    public static func totalAllocatedSize(of url: URL, limit: Int = 200_000) -> Int64? {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [],
            errorHandler: { _, _ in true }
        ) else { return nil }

        var total: Int64 = 0
        var visited = 0
        for case let child as URL in enumerator {
            if Task.isCancelled { return nil }
            visited += 1
            if visited > limit { return nil }
            let values = try? child.resourceValues(forKeys: Set(keys))
            if values?.isSymbolicLink == true { continue }
            guard values?.isRegularFile == true else { continue }
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total
    }
}
