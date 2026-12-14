import Foundation

/// Configuration for the background recursive name search (SRCH-02).
public struct RecursiveSearchConfiguration: Sendable, Equatable {
    /// Results are capped so a broad query cannot grow the list without bound.
    public var maxResults: Int
    /// Matches are pushed to the UI in batches of this size.
    public var batchSize: Int
    public var includeHidden: Bool
    /// Folder names skipped at any depth; never descended into.
    public var excludedDirectoryNames: Set<String>
    /// Paths relative to the search root that are skipped entirely (for
    /// example the user's Library caches).
    public var excludedRelativePathPrefixes: [String]

    public init(
        maxResults: Int = 5_000,
        batchSize: Int = 200,
        includeHidden: Bool = false,
        excludedDirectoryNames: Set<String> = [".git", "node_modules", ".build", "DerivedData", ".Trash"],
        excludedRelativePathPrefixes: [String] = ["Library/Caches"]
    ) {
        self.maxResults = maxResults
        self.batchSize = batchSize
        self.includeHidden = includeHidden
        self.excludedDirectoryNames = excludedDirectoryNames
        self.excludedRelativePathPrefixes = excludedRelativePathPrefixes
    }
}

public struct RecursiveSearchStats: Sendable, Equatable {
    public var scanned: Int
    public var matched: Int
    public var elapsed: TimeInterval
    public var truncated: Bool
    public var skippedErrors: Int

    public init(
        scanned: Int = 0,
        matched: Int = 0,
        elapsed: TimeInterval = 0,
        truncated: Bool = false,
        skippedErrors: Int = 0
    ) {
        self.scanned = scanned
        self.matched = matched
        self.elapsed = elapsed
        self.truncated = truncated
        self.skippedErrors = skippedErrors
    }
}

public enum RecursiveSearchEvent: Sendable {
    case batch([FileItem])
    case progress(RecursiveSearchStats)
    case finished(RecursiveSearchStats)
    case failed(String)
}

/// Owns the detached scan task. The AppModel keeps the handle so it can stop
/// IO when the query changes, the user cancels, or the tab closes.
public struct RecursiveSearchHandle: Sendable {
    public let events: AsyncStream<RecursiveSearchEvent>
    private let cancelTask: @Sendable () -> Void

    init(events: AsyncStream<RecursiveSearchEvent>, cancel: @escaping @Sendable () -> Void) {
        self.events = events
        cancelTask = cancel
    }

    public func cancel() {
        cancelTask()
    }
}

/// Recursive name search. All filesystem IO happens in a detached task; the
/// result is an AsyncStream of batches so the main actor only appends rows.
public enum RecursiveSearch {
    public static func start(
        root: URL,
        query: String,
        configuration: RecursiveSearchConfiguration = RecursiveSearchConfiguration(),
        progressInterval: TimeInterval = 0.1
    ) -> RecursiveSearchHandle {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let (stream, continuation) = AsyncStream<RecursiveSearchEvent>.makeStream()
        let task = Task.detached(priority: .userInitiated) {
            run(
                root: root,
                query: trimmed,
                configuration: configuration,
                progressInterval: progressInterval,
                continuation: continuation
            )
        }
        continuation.onTermination = { _ in task.cancel() }
        return RecursiveSearchHandle(events: stream, cancel: { task.cancel() })
    }

    private static func run(
        root: URL,
        query: String,
        configuration: RecursiveSearchConfiguration,
        progressInterval: TimeInterval,
        continuation: AsyncStream<RecursiveSearchEvent>.Continuation
    ) {
        let started = Date()
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            continuation.yield(.failed(DirectoryListerError.notDirectory(root).localizedDescription))
            continuation.finish()
            return
        }
        guard !query.isEmpty else {
            continuation.yield(.finished(RecursiveSearchStats()))
            continuation.finish()
            return
        }

        var options: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if !configuration.includeHidden { options.insert(.skipsHiddenFiles) }
        var skippedErrors = 0
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: DirectoryLister.resourceKeys,
            options: options,
            errorHandler: { _, _ in
                skippedErrors += 1
                return true
            }
        ) else {
            continuation.yield(.failed(DirectoryListerError.cannotRead(root, CocoaError(.fileReadUnknown)).localizedDescription))
            continuation.finish()
            return
        }

        let rootPath = root.standardizedFileURL.path
        let rootComponents = root.standardizedFileURL.pathComponents
        var results: [FileItem] = []
        var pending: [FileItem] = []
        var scanned = 0
        var matched = 0
        var lastProgress = Date()
        var truncated = false

        func stats() -> RecursiveSearchStats {
            RecursiveSearchStats(
                scanned: scanned,
                matched: matched,
                elapsed: Date().timeIntervalSince(started),
                truncated: truncated,
                skippedErrors: skippedErrors
            )
        }
        func flushPending() {
            guard !pending.isEmpty else { return }
            continuation.yield(.batch(pending))
            pending.removeAll(keepingCapacity: true)
        }

        while let url = enumerator.nextObject() as? URL {
            if Task.isCancelled { break }
            scanned += 1

            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
            let values = try? url.resourceValues(forKeys: keys)
            let symbolicLink = values?.isSymbolicLink ?? false
            if symbolicLink {
                if values?.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            let directory = values?.isDirectory ?? false
            if directory {
                let relative = relativePath(of: url, rootPath: rootPath, rootComponents: rootComponents)
                let name = url.lastPathComponent
                let excludedName = configuration.excludedDirectoryNames.contains(name)
                let excludedPath = configuration.excludedRelativePathPrefixes.contains { prefix in
                    relative == prefix || relative.hasPrefix(prefix + "/")
                }
                if excludedName || excludedPath {
                    if values?.isPackage != true { enumerator.skipDescendants() }
                    continue
                }
            }

            guard FileFilter.matches(name: url.lastPathComponent, query: query) else {
                let now = Date()
                if now.timeIntervalSince(lastProgress) >= progressInterval || scanned % 200 == 0 {
                    lastProgress = now
                    continuation.yield(.progress(stats()))
                }
                continue
            }

            if results.count >= configuration.maxResults {
                truncated = true
                break
            }
            guard let item = DirectoryLister.makeItem(url: url) else {
                skippedErrors += 1
                continue
            }
            let tagged = item.tags.isEmpty ? item.withTags(FileTags.names(at: url)) : item
            results.append(tagged)
            pending.append(tagged)
            matched += 1

            if pending.count >= configuration.batchSize {
                flushPending()
            }
            if results.count >= configuration.maxResults {
                truncated = true
                break
            }

            let now = Date()
            if now.timeIntervalSince(lastProgress) >= progressInterval {
                lastProgress = now
                continuation.yield(.progress(stats()))
            }
        }

        flushPending()
        if !Task.isCancelled {
            continuation.yield(.finished(stats()))
        } else {
            continuation.finish()
            return
        }
        continuation.finish()
    }

    private static func relativePath(of url: URL, rootPath: String, rootComponents: [String]) -> String {
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath) else { return url.lastPathComponent }
        let suffix = path.dropFirst(rootPath.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return suffix.isEmpty ? url.lastPathComponent : String(suffix)
    }
}
