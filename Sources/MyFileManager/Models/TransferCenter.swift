import Foundation
import MyFileManagerKit
import Observation

extension Notification.Name {
    static let showTransferQueue = Notification.Name("showTransferQueue")
    static let pauseTransfers = Notification.Name("pauseTransfers")
    static let resumeTransfers = Notification.Name("resumeTransfers")
}

extension Notification.Name {
    static let transferQueueFinished = Notification.Name("MyFileManager.transferQueueFinished")
}

@MainActor
@Observable
final class TransferCenter {
    static let shared = TransferCenter()

    private let queue = TransferQueue()
    private(set) var jobs: [TransferJob] = []
    private(set) var isPaused = false
    private var pollTask: Task<Void, Never>?
    private var wasBusy = false
    private var lastPersistedSignature: [String] = []

    init() {
        if let restored = Self.loadJournal() {
            Task { [weak self] in
                guard let self else { return }
                await self.queue.restore(restored)
                await self.refresh()
            }
        }
    }

    private static var journalURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("MyFileManager", isDirectory: true)
            .appendingPathComponent("transfer-queue.json")
    }

    private static func loadJournal() -> [TransferJob]? {
        guard let jobs = try? TransferQueueJournal().load(from: journalURL) else { return nil }
        return jobs
    }

    private func persistIfNeeded() {
        let signature = jobs.map { job in
            "\(job.id.uuidString)|\(stateTag(job.state))|\(job.destination?.path ?? "")"
        }
        guard signature != lastPersistedSignature else { return }
        lastPersistedSignature = signature
        let url = Self.journalURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? TransferQueueJournal().save(jobs, to: url)
    }

    private func stateTag(_ state: TransferJob.State) -> String {
        switch state {
        case .queued: return "queued"
        case .running: return "running"
        case .paused: return "paused"
        case .completed: return "completed"
        case .failed(let message): return "failed:\(message)"
        case .cancelled: return "cancelled"
        }
    }

    var isBusy: Bool {
        jobs.contains { [.queued, .running, .paused].contains($0.state) }
    }

    func enqueue(_ sources: [URL], to directory: URL) async {
        guard !sources.isEmpty else { return }
        await queue.enqueue(sources, to: directory, policy: .keepBoth)
        await refresh()
        await queue.start()
        startPolling()
    }

    /// Enqueue with a conflict preflight. The user makes one decision for all
    /// conflicting names before any file system mutation starts.
    func enqueueResolved(_ sources: [URL], to directory: URL) async {
        guard !sources.isEmpty else { return }
        let fm = FileManager.default
        let destinationPath = directory.standardizedFileURL.path
        let candidateSources = sources.filter { source in
            let sourceParent = source.deletingLastPathComponent().standardizedFileURL.path
            guard sourceParent != destinationPath else { return false }
            let target = directory.appendingPathComponent(source.lastPathComponent)
            return fm.fileExists(atPath: target.path)
        }

        var policies = Array(repeating: TransferConflictPolicy.keepBoth, count: sources.count)
        var backupReplaced = false
        if !candidateSources.isEmpty {
            let conflicts = ConflictDetector.conflicts(for: candidateSources, in: directory)
            guard let outcome = ConflictPrompt.resolve(conflicts, destination: directory) else { return }
            let conflictSources = Set(conflicts.map(\.source))
            for (index, source) in sources.enumerated() where conflictSources.contains(source) {
                policies[index] = outcome.policy
            }
            backupReplaced = outcome.backupReplaced
        }

        await queue.enqueue(sources, to: directory, policies: policies, backupReplaced: backupReplaced)
        await refresh()
        await queue.start()
        startPolling()
    }

    func pause() {
        Task {
            await queue.pause()
            await refresh()
        }
    }

    func resume() {
        Task {
            await queue.resume()
            await refresh()
            startPolling()
        }
    }

    func cancel(_ id: UUID) {
        Task {
            await queue.cancel(id)
            await refresh()
        }
    }

    func retry(_ id: UUID) {
        Task {
            await queue.retry(id)
            await refresh()
            startPolling()
        }
    }

    func retryFailed() {
        Task {
            let snapshot = await queue.snapshot()
            for job in snapshot {
                switch job.state {
                case .failed, .cancelled:
                    await queue.retry(job.id)
                default:
                    break
                }
            }
            await refresh()
            startPolling()
        }
    }

    var hasRetryableJobs: Bool {
        jobs.contains {
            switch $0.state {
            case .failed, .cancelled: return true
            default: return false
            }
        }
    }

    private func refresh() async {
        jobs = await queue.snapshot()
        isPaused = await queue.isPaused()
        persistIfNeeded()
        if wasBusy, !isBusy {
            NotificationCenter.default.post(name: .transferQueueFinished, object: nil)
        }
        wasBusy = isBusy
    }

    private func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                if !self.isBusy { break }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
            self?.pollTask = nil
            await self?.refresh()
        }
    }
}
