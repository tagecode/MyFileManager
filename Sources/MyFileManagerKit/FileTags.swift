import Darwin
import Foundation

/// Reads Finder tags straight from the extended attribute. `URLResourceValues`
/// costs a full stat plus xattr per file; this is only the xattr.
public enum FileTags {
    private static let attribute = "com.apple.metadata:_kMDItemUserTags"

    public static func names(at url: URL) -> [String] {
        let path = url.path
        let size = getxattr(path, attribute, nil, 0, 0, 0)
        guard size > 0 else { return [] }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { raw -> Int in
            guard let base = raw.baseAddress else { return -1 }
            return getxattr(path, attribute, base, raw.count, 0, 0)
        }
        guard read == size,
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String]
        else { return [] }
        return plist
    }
}
