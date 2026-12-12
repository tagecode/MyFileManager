import Foundation
import UniformTypeIdentifiers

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
    /// Localized type description when it was cheap to ask for, e.g. "PNG image".
    public let kind: String?
    /// Finder tags. Empty for the bulk reader, which cannot read them cheaply.
    public let tags: [String]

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
        cloudStatus: CloudStatus,
        kind: String? = nil,
        tags: [String] = []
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
        self.kind = kind
        self.tags = tags
    }

    public var url: URL { id }

    /// Returns a copy with Finder tags filled in after the fast listing.
    public func withTags(_ tags: [String]) -> FileItem {
        FileItem(
            id: id,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isSymbolicLink: isSymbolicLink,
            isHidden: isHidden,
            size: size,
            modified: modified,
            createdAt: createdAt,
            isUbiquitous: isUbiquitous,
            cloudStatus: cloudStatus,
            kind: kind,
            tags: tags
        )
    }

    /// True when a double click should enter the item instead of opening it.
    public var isBrowsableDirectory: Bool { isDirectory && !isPackage }

    /// Kind is shown in the list even when the bulk reader had no description.
    public var displayKind: String {
        if let kind, !kind.isEmpty { return kind }
        if isPackage { return String(localized: "Application") }
        if isDirectory { return String(localized: "Folder") }
        if let type = UTType(filenameExtension: url.pathExtension) {
            return type.localizedDescription ?? String(localized: "Document")
        }
        return String(localized: "Document")
    }
}

public enum FileSortKey: String, CaseIterable, Sendable {
    case name
    case modified
    case size
}

public enum FileSort {
    /// Folders first by default, then the requested key, then a stable name tie-break.
    /// First paint does not have sizes or dates yet; sorting by localized
    /// names directly avoids paying for the full comparator on 100k rows.
    public static func sortedForFirstPaint(_ items: [FileItem]) -> [FileItem] {
        items.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
            let result = lhs.name.localizedStandardCompare(rhs.name)
            if result == .orderedSame { return lhs.name < rhs.name }
            return result == .orderedAscending
        }
    }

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
