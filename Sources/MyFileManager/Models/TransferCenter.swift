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

    init() {}

    var isBusy: Bool {
        jobs.contains { [.queued, .running, .paused].contains($0.state) }
    }

    func enqueue(_ sources: [URL], to directory: URL) {
        guard !sources.isEmpty else { return }
        Task {
            await queue.enqueue(sources, to: directory, policy: .keepBoth)
            await refresh()
            await queue.start()
            startPolling()
        }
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

    private func refresh() async {
        jobs = await queue.snapshot()
        isPaused = await queue.isPaused()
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
