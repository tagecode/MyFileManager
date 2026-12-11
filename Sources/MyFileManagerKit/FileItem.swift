import Foundation

/// One entry in a directory listing. Immutable snapshot, safe to pass across tasks.
public struct FileItem: Identifiable, Hashable, Sendable {
    public enum CloudStatus: String, Hashable, Sendable {
        case local
        case notDownloaded
        case downloading
        case unknown
    }

    public let id: URL
    public let name: String
    public let isDirectory: Bool
    public let isPackage: Bool
    public let isSymbolicLink: Bool
    public let isHidden: Bool
    public let size: Int64?
    public let modified: Date?
    public let createdAt: Date?
    public let isUbiquitous: Bool
    public let cloudStatus: CloudStatus

    public init(
        id: URL,
        name: String,
        isDirectory: Bool,
        isPackage: Bool,
        isSymbolicLink: Bool,
        isHidden: Bool,
        size: Int64?,
        modified: Date?,
        createdAt: Date?,
        isUbiquitous: Bool,
        cloudStatus: CloudStatus
    ) {
        self.id = id
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.isSymbolicLink = isSymbolicLink
        self.isHidden = isHidden
        self.size = size
        self.modified = modified
        self.createdAt = createdAt
        self.isUbiquitous = isUbiquitous
        self.cloudStatus = cloudStatus
    }

    public var url: URL { id }

    /// True when a double click should enter the item instead of opening it.
    public var isBrowsableDirectory: Bool { isDirectory && !isPackage }
}

public enum FileSortKey: String, CaseIterable, Sendable {
    case name
    case modified
    case size
}

public enum FileSort {
    /// Folders first by default, then the requested key, then a stable name tie-break.
    public static func sorted(
        _ items: [FileItem],
        by key: FileSortKey = .name,
        ascending: Bool = true,
        foldersFirst: Bool = true
    ) -> [FileItem] {
        items.sorted { lhs, rhs in
            if foldersFirst, lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            let ordered: Bool
            switch key {
            case .name:
                ordered = lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .modified:
                let left = lhs.modified ?? .distantPast
                let right = rhs.modified ?? .distantPast
                ordered = left == right
                    ? lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                    : left < right
            case .size:
                let left = lhs.size ?? -1
                let right = rhs.size ?? -1
                ordered = left == right
                    ? lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                    : left < right
            }
            return ascending ? ordered : !ordered
        }
    }
}

/// Synthetic listings so performance work can be measured without touching disk.
public enum FileListBenchmark {
    public static func syntheticItems(count: Int) -> [FileItem] {
        let base = URL(fileURLWithPath: "/tmp/MyFileManagerBenchmark")
        var result: [FileItem] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            let isDirectory = index % 10 == 0
            let name = String(format: "item-%06d", index)
            let url = base.appendingPathComponent(name, isDirectory: isDirectory)
            result.append(
                FileItem(
                    id: url,
                    name: name,
                    isDirectory: isDirectory,
                    isPackage: false,
                    isSymbolicLink: false,
                    isHidden: false,
                    size: isDirectory ? nil : Int64(index) * 41,
                    modified: Date(timeIntervalSince1970: 1_700_000_000 + Double(index)),
                    createdAt: nil,
                    isUbiquitous: false,
                    cloudStatus: .unknown
                )
            )
        }
        return result
    }
}
