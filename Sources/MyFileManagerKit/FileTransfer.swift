import Foundation

/// Copy, move, or duplicate one item without ever replacing an existing item.
public enum TransferStyle: Sendable, Equatable {
    case copy
    case move
    case duplicate
}

public enum FileTransferError: LocalizedError, Equatable {
    case sameLocation(URL)
    case insideItself(URL)
    case destinationExists(URL)
    case missingSource(URL)
    case operationFailed(URL, String)

    public var errorDescription: String? {
        switch self {
        case .sameLocation(let url):
            return String(localized: "“\(url.lastPathComponent)” is already in this folder.")
        case .insideItself(let url):
            return String(localized: "“\(url.lastPathComponent)” can’t be moved inside itself.")
        case .destinationExists(let url):
            return String(localized: "“\(url.lastPathComponent)” already exists.")
        case .missingSource(let url):
            return String(localized: "“\(url.lastPathComponent)” no longer exists.")
        case .operationFailed(let url, let message):
            return String(localized: "Couldn’t transfer “\(url.lastPathComponent)”: \(message)")
        }
    }
}

public enum FileTransfer {
    /// A destination in `directory` that does not exist yet. Same-directory
    /// pastes get “name 2”, duplicates get “name copy”, matching Finder.
    public static func destination(
        for source: URL,
        in directory: URL,
        style: TransferStyle,
        fileManager: FileManager = .default
    ) throws -> URL {
        guard fileManager.fileExists(atPath: source.path) else {
            throw FileTransferError.missingSource(source)
        }
        let isDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        let name = source.lastPathComponent
        let words = split(name: name, isDirectory: isDirectory)

        let base = style == .duplicate ? "\(words.base) copy" : words.base
        var candidate = directory.appendingPathComponent(base + words.extension, isDirectory: isDirectory)
        var number = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent(
                "\(base) \(number)\(words.extension)",
                isDirectory: isDirectory
            )
            number += 1
        }
        return candidate
    }

    public static func perform(
        source: URL,
        destination: URL,
        style: TransferStyle,
        fileManager: FileManager = .default
    ) throws {
        guard fileManager.fileExists(atPath: source.path) else {
            throw FileTransferError.missingSource(source)
        }
        let sourcePath = source.standardizedFileURL.path
        let destinationPath = destination.standardizedFileURL.path

        if style == .move, sourcePath == destinationPath {
            throw FileTransferError.sameLocation(source)
        }
        let isDirectory = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        if isDirectory, destinationPath.hasPrefix(sourcePath + "/") {
            throw FileTransferError.insideItself(source)
        }
        guard !fileManager.fileExists(atPath: destination.path) else {
            throw FileTransferError.destinationExists(destination)
        }

        do {
            switch style {
            case .move:
                // FileManager moves across volumes by copying and removing.
                try fileManager.moveItem(at: source, to: destination)
            case .copy, .duplicate:
                try fileManager.copyItem(at: source, to: destination)
            }
        } catch {
            throw FileTransferError.operationFailed(source, error.localizedDescription)
        }
    }

    private static func split(name: String, isDirectory: Bool) -> (base: String, extension: String) {
        guard !isDirectory, let dot = name.lastIndex(of: "."), dot != name.startIndex else {
            return (name, "")
        }
        let suffix = String(name[name.index(after: dot)...])
        guard !suffix.isEmpty else { return (name, "") }
        return (String(name[..<dot]), "." + suffix)
    }
}
