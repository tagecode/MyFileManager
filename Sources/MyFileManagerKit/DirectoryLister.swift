import Foundation

public enum DirectoryListerError: LocalizedError {
    case notDirectory(URL)
    case cannotRead(URL, Error)

    public var errorDescription: String? {
        switch self {
        case .notDirectory(let url):
            return "「\(url.lastPathComponent)」不是文件夹"
        case .cannotRead(let url, let error):
            return "无法读取「\(url.lastPathComponent)」：\(error.localizedDescription)"
        }
    }
}

public enum DirectoryLister {
    static let resourceKeys: [URLResourceKey] = [
        .isDirectoryKey,
        .isPackageKey,
        .isSymbolicLinkKey,
        .isHiddenKey,
        .fileSizeKey,
        .contentModificationDateKey,
        .creationDateKey,
        .isUbiquitousItemKey,
        .ubiquitousItemDownloadingStatusKey,
        .localizedNameKey,
    ]

    /// Shallow listing of a folder. Hidden entries are skipped unless asked for.
    public static func items(at url: URL, includeHidden: Bool = false) throws -> [FileItem] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw DirectoryListerError.notDirectory(url)
        }

        var options: FileManager.DirectoryEnumerationOptions = []
        if !includeHidden {
            options.insert(.skipsHiddenFiles)
        }

        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: resourceKeys,
                options: options
            )
        } catch {
            throw DirectoryListerError.cannotRead(url, error)
        }

        return FileSort.sorted(urls.compactMap(makeItem))
    }

    /// Reads one URL into a snapshot. Returns nil for entries that vanish mid-listing.
    public static func makeItem(url: URL) -> FileItem? {
        guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)) else {
            return nil
        }
        let isDirectory = values.isDirectory ?? false
        let isPackage = values.isPackage ?? false
        let isSymbolicLink = values.isSymbolicLink ?? false
        let isUbiquitous = values.isUbiquitousItem ?? false
        return FileItem(
            id: url,
            name: values.localizedName ?? url.lastPathComponent,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isSymbolicLink: isSymbolicLink,
            isHidden: values.isHidden ?? false,
            size: isDirectory ? nil : values.fileSize.map(Int64.init),
            modified: values.contentModificationDate,
            createdAt: values.creationDate,
            isUbiquitous: isUbiquitous,
            cloudStatus: cloudStatus(values, isUbiquitous: isUbiquitous)
        )
    }

    private static func cloudStatus(_ values: URLResourceValues, isUbiquitous: Bool) -> FileItem.CloudStatus {
        guard isUbiquitous else { return .unknown }
        switch values.ubiquitousItemDownloadingStatus?.rawValue {
        case URLUbiquitousItemDownloadingStatus.current.rawValue,
             URLUbiquitousItemDownloadingStatus.downloaded.rawValue:
            return .local
        case URLUbiquitousItemDownloadingStatus.notDownloaded.rawValue:
            return .notDownloaded
        default:
            return .unknown
        }
    }
}
