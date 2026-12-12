import Foundation

/// What to do when the destination already exists.
public enum TransferConflictPolicy: String, Sendable, CaseIterable {
    case skip
    case replace
    case keepBoth
}

public struct TransferProgress: Sendable, Equatable {
    public var bytesCopied: Int64
    public var totalBytes: Int64
    public var filesCopied: Int
    public var filesTotal: Int
    public var bytesPerSecond: Double
    public var estimatedRemaining: TimeInterval?

    public var fraction: Double {
        totalBytes > 0 ? min(1, Double(bytesCopied) / Double(totalBytes)) : 0
    }
}

public enum TransferError: Error, Equatable {
    case sourceMissing
    case destinationExists
    case cancelled
    case diskFull
    case copyFailed(String)
}

/// One file/folder copy. Every copy lands in a `.mfm-tmp-…` sibling first and
/// is renamed into place only after it is complete, so an interrupted run
/// never leaves a half-written destination with the real name.
public struct TransferEngine: Sendable {
    public init() {}

    public func copy(
        from source: URL,
        to destination: URL,
        policy: TransferConflictPolicy = .replace,
        progress: (@Sendable (TransferProgress) -> Void)? = nil
    ) async throws -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { throw TransferError.sourceMissing }

        let target = try resolveDestination(source: source, destination: destination, policy: policy)
        guard let target else { return nil }
        if fm.fileExists(atPath: destination.path), policy == .skip { return nil }

        let temp = destination.deletingLastPathComponent()
            .appendingPathComponent(".mfm-tmp-\(UUID().uuidString)", isDirectory: false)
        defer { try? fm.removeItem(at: temp) }

        let isDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let total = isDirectory ? directorySize(source) : fileSize(source)

        if isDirectory {
            try fm.copyItem(at: source, to: temp)
            progress?(TransferProgress(
                bytesCopied: total,
                totalBytes: total,
                filesCopied: 1,
                filesTotal: 1,
                bytesPerSecond: 0,
                estimatedRemaining: 0
            ))
        } else {
            try copyFile(source: source, to: temp, total: total, progress: progress)
        }

        try Task.checkCancellation()

        if fm.fileExists(atPath: target.path) {
            _ = try fm.replaceItemAt(target, withItemAt: temp)
        } else {
            try fm.moveItem(at: temp, to: target)
        }
        return target
    }

    private func resolveDestination(
        source: URL,
        destination: URL,
        policy: TransferConflictPolicy
    ) throws -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: destination.path) else { return destination }
        switch policy {
        case .skip:
            return nil
        case .replace:
            return destination
        case .keepBoth:
            let directory = destination.deletingLastPathComponent()
            let base = destination.deletingPathExtension().lastPathComponent
            let ext = destination.pathExtension
            var index = 2
            while true {
                let name = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
                let candidate = directory.appendingPathComponent(name)
                if !fm.fileExists(atPath: candidate.path) { return candidate }
                index += 1
            }
        }
    }

    private func copyFile(
        source: URL,
        to temp: URL,
        total: Int64,
        progress: (@Sendable (TransferProgress) -> Void)?
    ) throws {
        let fm = FileManager.default
        guard fm.createFile(atPath: temp.path, contents: nil) else {
            throw TransferError.copyFailed("Could not create \(temp.path)")
        }
        let input = try FileHandle(forReadingFrom: source)
        let output = try FileHandle(forWritingTo: temp)
        defer {
            try? input.close()
            try? output.close()
        }

        let started = Date()
        var copied: Int64 = 0
        let chunkSize = 1 << 20
        while true {
            try Task.checkCancellation()
            guard let data = try input.read(upToCount: chunkSize), !data.isEmpty else { break }
            try output.write(contentsOf: data)
            copied += Int64(data.count)
            let elapsed = max(Date().timeIntervalSince(started), 0.001)
            let rate = Double(copied) / elapsed
            let remaining = rate > 0 ? Double(total - copied) / rate : nil
            progress?(TransferProgress(
                bytesCopied: copied,
                totalBytes: total,
                filesCopied: 1,
                filesTotal: 1,
                bytesPerSecond: rate,
                estimatedRemaining: remaining
            ))
        }
        try output.synchronize()
        try Task.checkCancellation()
        if let attributes = try? fm.attributesOfItem(atPath: source.path) {
            try? fm.setAttributes(attributes, ofItemAtPath: temp.path)
        }
    }

    private func fileSize(_ url: URL) -> Int64 {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
    }

    private func directorySize(_ url: URL) -> Int64 {
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }
        var total: Int64 = 0
        for case let child as URL in enumerator {
            let values = try? child.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
    }
}
