import Foundation

/// A decision for one source/target pair before a transfer starts. Keeping the
/// decision separate from execution lets a batch resolve every conflict first
/// and only then touch the file system.
public struct ConflictResolution: Sendable, Equatable, Codable {
    public enum Choice: String, Sendable, Codable, CaseIterable {
        case skip
        case keepBoth
        case replace
        case replaceOlder
        case replaceNewer
    }

    public let source: URL
    public let destination: URL
    public let sourceSize: Int64?
    public let destinationSize: Int64?
    public let sourceModified: Date?
    public let destinationModified: Date?
    public let isDirectory: Bool
    public var choice: Choice

    public init(
        source: URL,
        destination: URL,
        sourceSize: Int64? = nil,
        destinationSize: Int64? = nil,
        sourceModified: Date? = nil,
        destinationModified: Date? = nil,
        isDirectory: Bool = false,
        choice: Choice = .keepBoth
    ) {
        self.source = source
        self.destination = destination
        self.sourceSize = sourceSize
        self.destinationSize = destinationSize
        self.sourceModified = sourceModified
        self.destinationModified = destinationModified
        self.isDirectory = isDirectory
        self.choice = choice
    }

    public func transferPolicy() -> TransferConflictPolicy {
        switch choice {
        case .skip:
            return .skip
        case .keepBoth:
            return .keepBoth
        case .replace:
            return .replace
        case .replaceOlder:
            guard let sourceModified, let destinationModified,
                  destinationModified < sourceModified else { return .skip }
            return .replace
        case .replaceNewer:
            guard let sourceModified, let destinationModified,
                  sourceModified < destinationModified else { return .skip }
            return .replace
        }
    }
}

public enum ConflictDetector {
    /// Return one resolution for each source whose destination name is already
    /// occupied in `directory`. Metadata is read up front for the UI panel.
    public static func conflicts(
        for sources: [URL],
        in directory: URL,
        fileManager: FileManager = .default
    ) -> [ConflictResolution] {
        var seen = Set<String>()
        var result: [ConflictResolution] = []
        for source in sources {
            let dest = directory.appendingPathComponent(source.lastPathComponent)
            let duplicateInBatch = !seen.insert(source.lastPathComponent).inserted
            guard duplicateInBatch || fileManager.fileExists(atPath: dest.path) else { continue }
            let sourceValues = metadata(source, fileManager: fileManager)
            let destinationValues = metadata(dest, fileManager: fileManager)
            result.append(ConflictResolution(
                source: source,
                destination: dest,
                sourceSize: sourceValues.size,
                destinationSize: destinationValues.size,
                sourceModified: sourceValues.modified,
                destinationModified: destinationValues.modified,
                isDirectory: sourceValues.isDirectory
            ))
        }
        return result
    }

    private static func metadata(
        _ url: URL,
        fileManager: FileManager
    ) -> (size: Int64?, modified: Date?, isDirectory: Bool) {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isDirectoryKey])
        return (
            values?.fileSize.map(Int64.init),
            values?.contentModificationDate,
            values?.isDirectory ?? false
        )
    }
}
