import Foundation

public enum DirectoryListerError: LocalizedError {
    case notDirectory(URL)
    case cannotRead(URL, Error)

    public var errorDescription: String? {
        switch self {
        case .notDirectory(let url):
            return String(localized: "“\(url.lastPathComponent)” is not a folder")
        case .cannotRead(let url, let error):
            return String(localized: "Can’t read “\(url.lastPathComponent)”: \(error.localizedDescription)")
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
        .localizedTypeDescriptionKey,
        .tagNamesKey,
    ]

    /// Shallow listing of a folder. Hidden entries are skipped unless asked for.
    ///
    /// Local folders use `getattrlistbulk`, which is roughly ten times faster
    /// than `URL.resourceValues` on large directories. iCloud folders keep the
    /// resource-values path because only it reports download state; anything
    /// `getattrlistbulk` cannot handle falls back to the same path.
    public static func usesBulkReader(at url: URL) -> Bool { !isUbiquitous(url) }

    /// Fast name-only pass used for the first paint of a local folder.
    public static func names(at url: URL, includeHidden: Bool = false) throws -> [FileItem] {
        guard usesBulkReader(at: url) else {
            return try itemsUsingResourceValues(at: url, includeHidden: includeHidden)
        }
        // Deliberately unsorted: sorting 100k localized names costs seconds.
        // The view shows the filesystem order for the first paint and the full
        // listing replaces it with the sorted, complete result.
        return try BulkDirectoryLister.names(at: url, includeHidden: includeHidden)
            .map { $0.isSymbolicLink ? resolvingSymlink($0) : $0 }
    }

    /// The rows shown for the first paint. Large folders skip the localized
    /// sort here and show the filesystem order until the sorted full listing
    /// replaces them; sorting 100k collated names costs more than the read.
    public static let firstPaintSortLimit = 2_000

    public static func firstPaint(at url: URL, includeHidden: Bool = false) throws -> [FileItem] {
        let names = try names(at: url, includeHidden: includeHidden)
        guard names.count <= firstPaintSortLimit else { return names }
        return FileSort.sortedForFirstPaint(names)
    }

    public static func items(at url: URL, includeHidden: Bool = false) throws -> [FileItem] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw DirectoryListerError.notDirectory(url)
        }

        if isUbiquitous(url) {
            return try itemsUsingResourceValues(at: url, includeHidden: includeHidden)
        }
        do {
            let items = try BulkDirectoryLister.items(at: url, includeHidden: includeHidden)
                .map(resolvingSymlink)
            // The bulk reader reports a symlink as a non-folder. Once it is
            // resolved into a folder, the name order no longer puts it with
            // the other folders, so restore the folders-first invariant. This
            // only costs a sort in folders that actually contain such links.
            if items.contains(where: { $0.isSymbolicLink && $0.isDirectory }) {
                return FileSort.sorted(items)
            }
            return items
        } catch {
            return try itemsUsingResourceValues(at: url, includeHidden: includeHidden)
        }
    }

    /// The full-fidelity reader: one `URLResourceValues` call per entry. Kept as
    /// the iCloud path, the fallback, and the reference the bulk reader is
    /// tested against.
    static func itemsUsingResourceValues(at url: URL, includeHidden: Bool = false) throws -> [FileItem] {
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

    private static func isUbiquitous(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem) ?? false
    }

    /// `getattrlistbulk` reports a symlink as a link. Opening a folder symlink
    /// should still navigate, like Finder, so resolve the target type.
    private static func resolvingSymlink(_ item: FileItem) -> FileItem {
        guard item.isSymbolicLink else { return item }
        let target = item.url.resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return item }
        let values = try? target.resourceValues(forKeys: [.isPackageKey])
        return FileItem(
            id: item.id,
            name: item.name,
            isDirectory: true,
            isPackage: values?.isPackage ?? false,
            isSymbolicLink: true,
            isHidden: item.isHidden,
            size: nil,
            modified: item.modified,
            createdAt: item.createdAt,
            isUbiquitous: false,
            cloudStatus: .unknown
        )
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
