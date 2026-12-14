import Foundation

/// What to do when the destination already exists.
public enum TransferConflictPolicy: String, Sendable, CaseIterable, Codable {
    case skip
    case replace
    case keepBoth
}

public struct TransferProgress: Sendable, Equatable, Codable {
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
            do {
                try output.write(contentsOf: data)
            } catch let error as NSError where error.domain == NSCocoaErrorDomain
                && error.code == NSFileWriteOutOfSpaceError {
                throw TransferError.diskFull
            }
            copied += Int64(data.count)
            if let raw = ProcessInfo.processInfo.environment["MFM_THROTTLE_BYTES_PER_SECOND"],
               let limit = Double(raw), limit > 0 {
                let micros = Double(data.count) / limit * 1_000_000
                usleep(useconds_t(max(0, micros)))
            }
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

public struct TransferJob: Identifiable, Sendable, Equatable, Codable {
    public enum State: Equatable, Sendable, Codable {
        case queued
        case running
        case paused
        case completed
        case failed(String)
        case cancelled
    }

    public let id: UUID
    public let source: URL
    public let destinationDirectory: URL
    public let policy: TransferConflictPolicy
    public let backupReplaced: Bool
    public var state: State
    public var progress: TransferProgress
    public var destination: URL?

    public init(
        id: UUID = UUID(),
        source: URL,
        destinationDirectory: URL,
        policy: TransferConflictPolicy = .keepBoth,
        backupReplaced: Bool = false
    ) {
        self.id = id
        self.source = source
        self.destinationDirectory = destinationDirectory
        self.policy = policy
        self.backupReplaced = backupReplaced
        state = .queued
        progress = TransferProgress(
            bytesCopied: 0,
            totalBytes: 0,
            filesCopied: 0,
            filesTotal: 1,
            bytesPerSecond: 0,
            estimatedRemaining: nil
        )
    }
}

/// Encodes the queue so unfinished jobs survive an app relaunch.
public struct TransferQueueJournal: Sendable {
    public init() {}

    public func save(_ jobs: [TransferJob], to url: URL) throws {
        let data = try JSONEncoder().encode(jobs)
        try data.write(to: url, options: .atomic)
    }

    public func load(from url: URL) throws -> [TransferJob] {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([TransferJob].self, from: data)
    }
}

/// Sequential transfer queue. Pause takes effect between files; the file in
/// flight is allowed to finish so no partial destination is left behind.
public actor TransferQueue {
    public private(set) var jobs: [TransferJob] = []
    private var worker: Task<Void, Never>?
    private var currentTask: Task<URL?, Error>?
    private var currentJobID: UUID?
    private var paused = false

    public init() {}

    @discardableResult
    public func enqueue(
        _ sources: [URL],
        to directory: URL,
        policy: TransferConflictPolicy = .keepBoth
    ) -> [UUID] {
        enqueue(
            sources,
            to: directory,
            policies: Array(repeating: policy, count: sources.count),
            backupReplaced: false
        )
    }

    @discardableResult
    public func enqueue(
        _ sources: [URL],
        to directory: URL,
        policies: [TransferConflictPolicy],
        backupReplaced: Bool = false
    ) -> [UUID] {
        let newJobs = sources.enumerated().map { index, source in
            let policy = index < policies.count ? policies[index] : .keepBoth
            return TransferJob(
                source: source,
                destinationDirectory: directory,
                policy: policy,
                backupReplaced: backupReplaced
            )
        }
        jobs.append(contentsOf: newJobs)
        return newJobs.map(\.id)
    }

    public func start() {
        guard worker == nil, !paused else { return }
        worker = Task { [weak self] in
            await self?.run()
        }
    }

    public func pause() {
        paused = true
        for index in jobs.indices where jobs[index].state == .queued {
            jobs[index].state = .paused
        }
    }

    public func resume() {
        guard paused else { return }
        paused = false
        for index in jobs.indices where jobs[index].state == .paused {
            jobs[index].state = .queued
        }
        start()
    }

    public func cancel(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        switch jobs[index].state {
        case .queued, .paused:
            jobs[index].state = .cancelled
        case .running:
            jobs[index].state = .cancelled
            if currentJobID == id {
                currentTask?.cancel()
            }
        case .completed, .failed, .cancelled:
            break
        }
    }

    public func cancelAll() {
        for index in jobs.indices where jobs[index].state != .completed {
            jobs[index].state = .cancelled
        }
        currentTask?.cancel()
    }

    /// Reset a failed or cancelled job so the queue can try it again.
    public func retry(_ id: UUID) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        switch jobs[index].state {
        case .failed, .cancelled:
            jobs[index].state = paused ? .paused : .queued
            jobs[index].progress = TransferProgress(
                bytesCopied: 0,
                totalBytes: 0,
                filesCopied: 0,
                filesTotal: 1,
                bytesPerSecond: 0,
                estimatedRemaining: nil
            )
            jobs[index].destination = nil
            if !paused { start() }
        default:
            break
        }
    }

    /// Reload a journal without auto-running it. Work that was in flight is
    /// parked as paused so the user can decide when to resume it.
    public func restore(_ saved: [TransferJob]) {
        var restored = saved
        var hasPending = false
        for index in restored.indices {
            switch restored[index].state {
            case .queued, .running:
                restored[index].state = .paused
                hasPending = true
            case .paused:
                hasPending = true
            case .completed, .failed, .cancelled:
                break
            }
        }
        jobs = restored
        paused = hasPending
    }

    public func snapshot() -> [TransferJob] { jobs }

    public func isPaused() -> Bool { paused }

    private func run() async {
        defer {
            worker = nil
            currentTask = nil
            currentJobID = nil
        }
        while !paused, !Task.isCancelled {
            guard let index = jobs.firstIndex(where: { $0.state == .queued }) else { break }
            jobs[index].state = .running
            let job = jobs[index]
            let task = Task {
                if job.backupReplaced, job.policy == .replace {
                    try transferReplacedItemToTrash(for: job)
                }
                return try await TransferEngine().copy(
                    from: job.source,
                    to: job.destinationDirectory.appendingPathComponent(job.source.lastPathComponent),
                    policy: job.policy
                ) { [weak self] progress in
                    Task { await self?.update(id: job.id, progress: progress) }
                }
            }
            currentTask = task
            currentJobID = job.id
            do {
                let destination = try await task.value
                if let currentIndex = jobs.firstIndex(where: { $0.id == job.id }) {
                    // Cancellation may arrive after the final move succeeded.
                    // Report the truth: the copy exists and is complete.
                    jobs[currentIndex].destination = destination
                    jobs[currentIndex].state = .completed
                }
            } catch TransferError.diskFull {
                if let currentIndex = jobs.firstIndex(where: { $0.id == job.id }) {
                    jobs[currentIndex].state = .failed(String(localized: "Not enough disk space"))
                }
                paused = true
            } catch is CancellationError {
                if let currentIndex = jobs.firstIndex(where: { $0.id == job.id }),
                   jobs[currentIndex].state == .running {
                    jobs[currentIndex].state = .cancelled
                }
            } catch {
                if let currentIndex = jobs.firstIndex(where: { $0.id == job.id }),
                   jobs[currentIndex].state != .cancelled {
                    jobs[currentIndex].state = .failed(error.localizedDescription)
                }
            }
            currentTask = nil
            currentJobID = nil
        }
    }

    private func transferReplacedItemToTrash(for job: TransferJob) throws {
        let target = job.destinationDirectory.appendingPathComponent(job.source.lastPathComponent)
        let fm = FileManager.default
        guard fm.fileExists(atPath: target.path) else { return }
        do {
            try fm.trashItem(at: target, resultingItemURL: nil)
        } catch {
            throw TransferError.copyFailed(
                String(localized: "Couldn’t move “\(target.lastPathComponent)” to the Trash: \(error.localizedDescription)")
            )
        }
    }

    private func update(id: UUID, progress: TransferProgress) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[index].progress = progress
    }
}
