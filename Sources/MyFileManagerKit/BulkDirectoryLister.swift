import Darwin
import Foundation

/// Name + metadata listing through `getattrlistbulk(2)`: one syscall returns
/// many directory entries instead of one `stat` per file.
///
/// `DirectoryLister` uses this for local folders and keeps the resource-values
/// reader for iCloud folders. It does not resolve symlinks (the caller does),
/// cannot tell iCloud placeholders from local files, and has no package flag:
/// it asks Foundation once per directory for that.
public enum BulkDirectoryLister {
    public enum Failure: Error, LocalizedError {
        case openFailed(path: String, code: Int32)
        case readFailed(code: Int32)
        case malformedBuffer

        public var errorDescription: String? {
            switch self {
            case let .openFailed(path, code):
                String(localized: "Can’t read directory “\(path)” (\(String(cString: strerror(code))))")
            case let .readFailed(code):
                String(localized: "Directory read failed (\(String(cString: strerror(code))))")
            case .malformedBuffer:
                String(localized: "Directory listing returned malformed data")
            }
        }
    }

    private static let bufferSize = 256 * 1024

    public static func items(at directory: URL, includeHidden: Bool = false) throws -> [FileItem] {
        let fd = directory.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        }
        guard fd >= 0 else {
            throw Failure.openFailed(path: directory.path, code: errno)
        }
        defer { close(fd) }

        var list = attrlist()
        list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        let common: UInt32 = ATTR_CMN_RETURNED_ATTRS
            | UInt32(bitPattern: ATTR_CMN_NAME)
            | UInt32(bitPattern: ATTR_CMN_OBJTYPE)
            | UInt32(bitPattern: ATTR_CMN_FLAGS)
            | UInt32(bitPattern: ATTR_CMN_MODTIME)
            | UInt32(bitPattern: ATTR_CMN_CRTIME)
        list.commonattr = common
        list.fileattr = UInt32(bitPattern: ATTR_FILE_DATALENGTH)

        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var result: [FileItem] = []
        result.reserveCapacity(128)

        while true {
            let count = buffer.withUnsafeMutableBytes { raw -> Int32 in
                getattrlistbulk(fd, &list, raw.baseAddress, raw.count, 0)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw Failure.readFailed(code: errno)
            }
            if count == 0 { break }

            try buffer.withUnsafeBytes { raw in
                var offset = 0
                for _ in 0..<Int(count) {
                    let entryLength = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                    guard entryLength >= 4 + 20, offset + entryLength <= raw.count else {
                        throw Failure.malformedBuffer
                    }
                    if let item = try parseEntry(
                        raw,
                        start: offset,
                        length: entryLength,
                        directory: directory,
                        includeHidden: includeHidden
                    ) {
                        result.append(item)
                    }
                    offset += entryLength
                }
            }
        }

        return FileSort.sorted(result, by: .name)
    }

    /// Names only: the first paint of a huge folder. No sizes, dates, or
    /// package checks, so it returns in a fraction of the full listing's time.
    public static func names(at directory: URL, includeHidden: Bool = false) throws -> [FileItem] {
        let fd = directory.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            return open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        }
        guard fd >= 0 else { throw Failure.openFailed(path: directory.path, code: errno) }
        defer { close(fd) }

        var list = attrlist()
        list.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        list.commonattr = ATTR_CMN_RETURNED_ATTRS
            | UInt32(bitPattern: ATTR_CMN_NAME)
            | UInt32(bitPattern: ATTR_CMN_OBJTYPE)
            | UInt32(bitPattern: ATTR_CMN_FLAGS)
        list.fileattr = 0

        var buffer = [UInt8](repeating: 0, count: bufferSize)
        var result: [FileItem] = []
        result.reserveCapacity(256)
        let basePath = directory.path.hasSuffix("/") ? directory.path : directory.path + "/"

        while true {
            let count = buffer.withUnsafeMutableBytes { raw -> Int32 in
                getattrlistbulk(fd, &list, raw.baseAddress, raw.count, 0)
            }
            if count < 0 {
                if errno == EINTR { continue }
                throw Failure.readFailed(code: errno)
            }
            if count == 0 { break }

            try buffer.withUnsafeBytes { raw in
                var offset = 0
                for _ in 0..<Int(count) {
                    let entryLength = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
                    guard entryLength >= 4 + 20, offset + entryLength <= raw.count else {
                        throw Failure.malformedBuffer
                    }
                    let end = offset + entryLength
                    var cursor = offset + 4
                    let returned = raw.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
                    cursor += 20
                    guard cursor <= end,
                          returned & UInt32(bitPattern: ATTR_CMN_NAME) != 0,
                          returned & UInt32(bitPattern: ATTR_CMN_OBJTYPE) != 0 else {
                        throw Failure.malformedBuffer
                    }
                    let nameOffset = Int(raw.loadUnaligned(fromByteOffset: cursor, as: Int32.self))
                    let nameLength = Int(raw.loadUnaligned(fromByteOffset: cursor + 4, as: UInt32.self))
                    let nameStart = cursor + nameOffset
                    guard nameLength >= 1, nameStart >= offset, nameStart + nameLength <= end else {
                        throw Failure.malformedBuffer
                    }
                    let nameBytes = UnsafeRawBufferPointer(rebasing: raw[nameStart..<nameStart + nameLength])
                    let name = String(decoding: nameBytes.dropLast(), as: UTF8.self)
                    cursor += 8
                    let objectType = raw.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
                    cursor += 4
                    var flags: UInt32 = 0
                    if returned & UInt32(bitPattern: ATTR_CMN_FLAGS) != 0 {
                        flags = raw.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
                    }
                    let isHidden = name.hasPrefix(".") || flags & UInt32(UF_HIDDEN) != 0
                    if isHidden, !includeHidden { offset += entryLength; continue }
                    let isDirectory = objectType == VDIR.rawValue
                    let url = URL(fileURLWithPath: basePath + name, isDirectory: isDirectory)
                    result.append(
                        FileItem(
                            id: url,
                            name: name,
                            isDirectory: isDirectory,
                            isPackage: false,
                            isSymbolicLink: objectType == VLNK.rawValue,
                            isHidden: isHidden,
                            size: nil,
                            modified: nil,
                            createdAt: nil,
                            isUbiquitous: false,
                            cloudStatus: .unknown
                        )
                    )
                    offset += entryLength
                }
            }
        }
        return result
    }

    private static func isPackageDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
    }

    private static func parseEntry(
        _ raw: UnsafeRawBufferPointer,
        start: Int,
        length: Int,
        directory: URL,
        includeHidden: Bool
    ) throws -> FileItem? {
        let end = start + length
        var cursor = start + 4

        // ATTR_CMN_RETURNED_ATTRS is always the first attribute in an entry.
        let returnedCommon = raw.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
        let returnedFile = raw.loadUnaligned(fromByteOffset: cursor + 12, as: UInt32.self)
        cursor += 20

        guard cursor <= end, returnedCommon & UInt32(bitPattern: ATTR_CMN_NAME) != 0 else {
            throw Failure.malformedBuffer
        }

        // Name is an attrreference_t: the bytes live at `reference + offset`.
        let nameOffset = Int(raw.loadUnaligned(fromByteOffset: cursor, as: Int32.self))
        let nameLength = Int(raw.loadUnaligned(fromByteOffset: cursor + 4, as: UInt32.self))
        let nameStart = cursor + nameOffset
        guard nameLength >= 1, nameStart >= start, nameStart + nameLength <= end else {
            throw Failure.malformedBuffer
        }
        let nameBytes = UnsafeRawBufferPointer(rebasing: raw[nameStart..<nameStart + nameLength])
        let name = String(decoding: nameBytes.dropLast(), as: UTF8.self)
        cursor += 8

        var objectType: UInt32 = 0
        if returnedCommon & UInt32(bitPattern: ATTR_CMN_OBJTYPE) != 0 {
            objectType = raw.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
            cursor += 4
        }

        // Common attributes arrive in bitmap order: creation time, then
        // modification time, then flags.
        var created: Date?
        if returnedCommon & UInt32(bitPattern: ATTR_CMN_CRTIME) != 0 {
            let value = raw.loadUnaligned(fromByteOffset: cursor, as: timespec.self)
            created = Date(timeIntervalSince1970: TimeInterval(value.tv_sec) + TimeInterval(value.tv_nsec) / 1_000_000_000)
            cursor += MemoryLayout<timespec>.size
        }

        var modified: Date?
        if returnedCommon & UInt32(bitPattern: ATTR_CMN_MODTIME) != 0 {
            let value = raw.loadUnaligned(fromByteOffset: cursor, as: timespec.self)
            modified = Date(timeIntervalSince1970: TimeInterval(value.tv_sec) + TimeInterval(value.tv_nsec) / 1_000_000_000)
            cursor += MemoryLayout<timespec>.size
        }

        var flags: UInt32 = 0
        if returnedCommon & UInt32(bitPattern: ATTR_CMN_FLAGS) != 0 {
            flags = raw.loadUnaligned(fromByteOffset: cursor, as: UInt32.self)
            cursor += 4
        }

        let isHidden = name.hasPrefix(".") || flags & UInt32(UF_HIDDEN) != 0
        if isHidden, !includeHidden { return nil }

        let isDirectory = objectType == VDIR.rawValue
        let isSymbolicLink = objectType == VLNK.rawValue
        var size: Int64?
        if returnedFile & UInt32(bitPattern: ATTR_FILE_DATALENGTH) != 0 {
            let dataLength = raw.loadUnaligned(fromByteOffset: cursor, as: Int64.self)
            if !isDirectory { size = dataLength }
        }

        let url = directory.appendingPathComponent(name)
        // `getattrlistbulk` has no package flag. UTType only knows installed
        // declarations, so ask Foundation for directories; there are usually
        // far fewer of them than files.
        let isPackage = isDirectory && isPackageDirectory(url)

        return FileItem(
            id: url,
            name: name,
            isDirectory: isDirectory,
            isPackage: isPackage,
            isSymbolicLink: isSymbolicLink,
            isHidden: isHidden,
            size: size,
            modified: modified,
            createdAt: created,
            isUbiquitous: false,
            cloudStatus: .unknown
        )
    }
}

public struct BulkListingComparison: Sendable {
    public let itemCount: Int
    public let fileManagerTime: Duration
    public let bulkTime: Duration
    /// Names that the two readers disagree about, if any.
    public let mismatchedNames: [String]
}

public enum BulkListingBenchmark {
    /// Lists `directory` with both readers after a warm-up and returns the
    /// slowest run of each.
    public static func compare(directory: URL, iterations: Int = 3) throws -> BulkListingComparison {
        _ = try DirectoryLister.itemsUsingResourceValues(at: directory, includeHidden: true)
        _ = try BulkDirectoryLister.items(at: directory, includeHidden: true)

        let clock = ContinuousClock()
        var fileManagerWorst = Duration.zero
        var bulkWorst = Duration.zero
        var latest: [FileItem] = []

        for _ in 0..<max(iterations, 1) {
            let slow = clock.measure {
                _ = try? DirectoryLister.itemsUsingResourceValues(at: directory, includeHidden: true)
            }
            fileManagerWorst = max(fileManagerWorst, slow)

            let fast = clock.measure {
                latest = (try? BulkDirectoryLister.items(at: directory, includeHidden: true)) ?? []
            }
            bulkWorst = max(bulkWorst, fast)
        }

        let fastNames = Set(latest.map(\.name))
        let slowNames = Set((try DirectoryLister.itemsUsingResourceValues(at: directory, includeHidden: true)).map(\.name))
        return BulkListingComparison(
            itemCount: latest.count,
            fileManagerTime: fileManagerWorst,
            bulkTime: bulkWorst,
            mismatchedNames: Array(fastNames.symmetricDifference(slowNames)).sorted()
        )
    }
}
