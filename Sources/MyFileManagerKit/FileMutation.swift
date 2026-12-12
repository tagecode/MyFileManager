import Foundation

public enum FileMutationError: LocalizedError {
    case emptyName
    case invalidName(String)
    case nameTooLong
    case destinationExists(URL)
    case noChange
    case protectedItem(URL)
    case missingSource(URL)
    case trashFailed(URL, String)
    case operationFailed(URL, String)

    public var errorDescription: String? {
        switch self {
        case .emptyName:
            return String(localized: "A name is required.")
        case .invalidName(let name):
            return String(localized: "“\(name)” contains a character that isn’t allowed.")
        case .nameTooLong:
            return String(localized: "The name is longer than 255 bytes.")
        case .destinationExists(let url):
            return String(localized: "“\(url.lastPathComponent)” already exists.")
        case .noChange:
            return String(localized: "The name didn’t change.")
        case .protectedItem(let url):
            return String(localized: "“\(url.lastPathComponent)” can’t be deleted.")
        case .missingSource(let url):
            return String(localized: "“\(url.lastPathComponent)” no longer exists.")
        case .trashFailed(let url, let message):
            return String(localized: "Couldn’t move “\(url.lastPathComponent)” to the Trash: \(message)")
        case .operationFailed(let url, let message):
            return String(localized: "Couldn’t change “\(url.lastPathComponent)”: \(message)")
        }
    }
}

/// A rename that has passed validation but has not touched the disk yet.
public struct RenamePlan: Sendable, Equatable {
    public let source: URL
    public let destination: URL
    public let changesExtension: Bool
    public let isCaseOnly: Bool

    public init(source: URL, destination: URL, changesExtension: Bool, isCaseOnly: Bool) {
        self.source = source
        self.destination = destination
        self.changesExtension = changesExtension
        self.isCaseOnly = isCaseOnly
    }
}

/// Validate and execute single-item renames. Batch rename is OPS-04 (P1).
public enum FileRenamer {
    public static func plan(item: FileItem, newName: String) throws -> RenamePlan {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FileMutationError.emptyName }
        guard newName != ".", newName != ".." else { throw FileMutationError.invalidName(newName) }
        guard newName.utf8.count <= 255 else { throw FileMutationError.nameTooLong }

        for scalar in newName.unicodeScalars {
            if scalar == "/" || scalar == ":" || scalar.value < 0x20 || scalar.value == 0x7F {
                throw FileMutationError.invalidName(newName)
            }
        }

        let parent = item.url.deletingLastPathComponent()
        let destination = parent.appendingPathComponent(newName, isDirectory: item.isDirectory)
        let sourcePath = item.url.standardizedFileURL.path
        let destinationPath = destination.standardizedFileURL.path
        if sourcePath == destinationPath { throw FileMutationError.noChange }

        let isCaseOnly = sourcePath.lowercased() == destinationPath.lowercased()
        if !isCaseOnly, FileManager.default.fileExists(atPath: destination.path) {
            throw FileMutationError.destinationExists(destination)
        }

        let oldExtension = item.isDirectory ? "" : item.url.pathExtension
        let newExtension = item.isDirectory ? "" : destination.pathExtension
        let changesExtension = oldExtension.caseInsensitiveCompare(newExtension) != .orderedSame

        return RenamePlan(
            source: item.url,
            destination: destination,
            changesExtension: changesExtension,
            isCaseOnly: isCaseOnly
        )
    }

    public static func perform(_ plan: RenamePlan) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: plan.source.path) else {
            throw FileMutationError.missingSource(plan.source)
        }

        if plan.isCaseOnly {
            let temporary = plan.source.deletingLastPathComponent()
                .appendingPathComponent(".mfm-rename-\(UUID().uuidString)")
            do {
                try fileManager.moveItem(at: plan.source, to: temporary)
            } catch {
                throw FileMutationError.operationFailed(plan.source, error.localizedDescription)
            }
            do {
                try fileManager.moveItem(at: temporary, to: plan.destination)
            } catch {
                try? fileManager.moveItem(at: temporary, to: plan.source)
                throw FileMutationError.operationFailed(plan.source, error.localizedDescription)
            }
            return
        }

        do {
            try fileManager.moveItem(at: plan.source, to: plan.destination)
        } catch {
            throw FileMutationError.operationFailed(plan.source, error.localizedDescription)
        }
    }

    public static func undo(_ plan: RenamePlan) throws {
        try perform(
            RenamePlan(
                source: plan.destination,
                destination: plan.source,
                changesExtension: plan.changesExtension,
                isCaseOnly: plan.isCaseOnly
            )
        )
    }
}

public struct TrashRecord: Sendable, Equatable {
    public let originalURL: URL
    public let trashedURL: URL

    public init(originalURL: URL, trashedURL: URL) {
        self.originalURL = originalURL
        self.trashedURL = trashedURL
    }
}

/// Trash, restore, and permanent delete. Destructive callers must confirm
/// before calling the permanent variant; these methods only protect the
/// volume root and the home folder.
public enum FileMutations {
    public static func isProtected(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        if path == "/" { return true }
        if path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path {
            return true
        }
        let values = try? url.resourceValues(forKeys: [.isVolumeKey])
        return values?.isVolume == true
    }

    @discardableResult
    public static func trash(_ url: URL) throws -> TrashRecord {
        guard !isProtected(url) else { throw FileMutationError.protectedItem(url) }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw FileMutationError.missingSource(url)
        }

        var resulting: NSURL?
        do {
            try FileManager.default.trashItem(at: url, resultingItemURL: &resulting)
        } catch {
            throw FileMutationError.trashFailed(url, error.localizedDescription)
        }
        guard let trashed = resulting as URL? else {
            throw FileMutationError.trashFailed(
                url,
                String(localized: "The Trash didn’t return a location.")
            )
        }
        return TrashRecord(originalURL: url, trashedURL: trashed)
    }

    public static func restore(_ record: TrashRecord) throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: record.trashedURL.path) else {
            throw FileMutationError.missingSource(record.trashedURL)
        }
        guard !fileManager.fileExists(atPath: record.originalURL.path) else {
            throw FileMutationError.destinationExists(record.originalURL)
        }
        do {
            try fileManager.moveItem(at: record.trashedURL, to: record.originalURL)
        } catch {
            throw FileMutationError.operationFailed(record.originalURL, error.localizedDescription)
        }
    }

    public static func deletePermanently(_ url: URL) throws {
        guard !isProtected(url) else { throw FileMutationError.protectedItem(url) }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw FileMutationError.missingSource(url)
        }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            throw FileMutationError.operationFailed(url, error.localizedDescription)
        }
    }
}
