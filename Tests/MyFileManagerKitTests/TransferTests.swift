import XCTest
@testable import MyFileManagerKit

final class TransferTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfm-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testCopiesFileAndLeavesNoTemporaryFile() async throws {
        let source = root.appendingPathComponent("a.txt")
        try Data("hello".utf8).write(to: source)
        let destination = root.appendingPathComponent("copies/a.txt")
        try FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let result = try await TransferEngine().copy(from: source, to: destination)

        XCTAssertEqual(result, destination)
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "hello")
        let leftovers = try FileManager.default.contentsOfDirectory(
            atPath: destination.deletingLastPathComponent().path
        )
        XCTAssertEqual(leftovers.filter { $0.hasPrefix(".mfm-tmp-") }.count, 0)
    }

    func testSkipLeavesExistingFile() async throws {
        let source = root.appendingPathComponent("a.txt")
        let destination = root.appendingPathComponent("b.txt")
        try Data("new".utf8).write(to: source)
        try Data("old".utf8).write(to: destination)

        let result = try await TransferEngine().copy(from: source, to: destination, policy: .skip)

        XCTAssertNil(result)
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "old")
    }

    func testReplaceOverwritesExistingFile() async throws {
        let source = root.appendingPathComponent("a.txt")
        let destination = root.appendingPathComponent("b.txt")
        try Data("new".utf8).write(to: source)
        try Data("old".utf8).write(to: destination)

        _ = try await TransferEngine().copy(from: source, to: destination, policy: .replace)

        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "new")
    }

    func testKeepBothFindsNextName() async throws {
        let source = root.appendingPathComponent("a.txt")
        let destination = root.appendingPathComponent("b.txt")
        try Data("new".utf8).write(to: source)
        try Data("old".utf8).write(to: destination)

        let result = try await TransferEngine().copy(from: source, to: destination, policy: .keepBoth)

        XCTAssertEqual(result?.lastPathComponent, "b 2.txt")
        XCTAssertEqual(try String(contentsOf: result!, encoding: .utf8), "new")
    }
}

final class TransferQueueTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfm-queue-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testPauseHoldsQueuedJobsUntilResume() async throws {
        let source = root.appendingPathComponent("a.txt")
        let target = root.appendingPathComponent("out", isDirectory: true)
        try Data("hello".utf8).write(to: source)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let queue = TransferQueue()
        await queue.enqueue([source], to: target)
        await queue.pause()
        await queue.start()
        try await Task.sleep(nanoseconds: 100_000_000)
        var jobs = await queue.snapshot()
        XCTAssertEqual(jobs.first?.state, .paused)

        await queue.resume()
        jobs = try await waitForCompletion(queue)
        XCTAssertEqual(jobs.first?.state, .completed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.appendingPathComponent("a.txt").path))
    }

    func testCancelledQueuedJobIsSkipped() async throws {
        let first = root.appendingPathComponent("a.txt")
        let second = root.appendingPathComponent("b.txt")
        let target = root.appendingPathComponent("out", isDirectory: true)
        try Data("a".utf8).write(to: first)
        try Data("b".utf8).write(to: second)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let queue = TransferQueue()
        let ids = await queue.enqueue([first, second], to: target)
        await queue.cancel(ids[0])
        await queue.start()
        let jobs = try await waitForCompletion(queue)
        XCTAssertEqual(jobs[0].state, .cancelled)
        XCTAssertEqual(jobs[1].state, .completed)
    }

    private func waitForCompletion(_ queue: TransferQueue) async throws -> [TransferJob] {
        for _ in 0..<100 {
            let jobs = await queue.snapshot()
            if jobs.allSatisfy({ $0.state == .completed || $0.state == .failed("") || $0.state == .cancelled }) {
                return jobs
            }
            if jobs.allSatisfy({ [.completed, .cancelled].contains($0.state) }) {
                return jobs
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        return await queue.snapshot()
    }
}

final class TransferRecoveryTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfm-recovery-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testJournalRoundTripsJobs() throws {
        let job = TransferJob(
            source: root.appendingPathComponent("source.txt"),
            destinationDirectory: root.appendingPathComponent("out", isDirectory: true),
            policy: .replace,
            backupReplaced: true
        )
        let journal = TransferQueueJournal()
        let url = root.appendingPathComponent("queue.json")

        try journal.save([job], to: url)
        let loaded = try journal.load(from: url)

        XCTAssertEqual(loaded, [job])
    }

    func testRestoreParksUnfinishedJobsAsPaused() async {
        let queue = TransferQueue()
        let queued = TransferJob(
            source: root.appendingPathComponent("a.txt"),
            destinationDirectory: root
        )
        var running = queued
        running.state = .running

        await queue.restore([queued, running])

        let jobs = await queue.snapshot()
        XCTAssertEqual(jobs.map(\.state), [.paused, .paused])
        let isPaused = await queue.isPaused()
        XCTAssertTrue(isPaused)
    }

    func testRetryRunsAFailedJobAgain() async throws {
        let target = root.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let source = root.appendingPathComponent("later.txt")
        let queue = TransferQueue()
        let ids = await queue.enqueue([source], to: target)
        await queue.start()

        var jobs = await queue.snapshot()
        for _ in 0..<100 where jobs.first?.state == .queued || jobs.first?.state == .running {
            try await Task.sleep(nanoseconds: 20_000_000)
            jobs = await queue.snapshot()
        }
        guard case .failed = jobs.first?.state else {
            return XCTFail("expected the missing source to fail, got \(jobs.first?.state as Any)")
        }

        try Data("recovered".utf8).write(to: source)
        await queue.retry(ids[0])
        jobs = await queue.snapshot()
        for _ in 0..<100 where jobs.first?.state != .completed {
            try await Task.sleep(nanoseconds: 20_000_000)
            jobs = await queue.snapshot()
        }

        XCTAssertEqual(jobs.first?.state, .completed)
        XCTAssertEqual(
            try String(contentsOf: target.appendingPathComponent("later.txt"), encoding: .utf8),
            "recovered"
        )
    }

    func testConflictResolutionMapsReplacementChoices() throws {
        let sourceDirectory = root.appendingPathComponent("src", isDirectory: true)
        let destinationDirectory = root.appendingPathComponent("dst", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: destinationDirectory, withIntermediateDirectories: true)
        let source = sourceDirectory.appendingPathComponent("design.pdf")
        let destination = destinationDirectory.appendingPathComponent("design.pdf")
        try Data("new".utf8).write(to: source)
        try Data("old".utf8).write(to: destination)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 2000)],
            ofItemAtPath: source.path
        )
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: 1000)],
            ofItemAtPath: destination.path
        )

        var conflict = try XCTUnwrap(
            ConflictDetector.conflicts(for: [source], in: destinationDirectory).first
        )
        XCTAssertEqual(conflict.destination, destination)
        conflict.choice = .replaceOlder
        XCTAssertEqual(conflict.transferPolicy(), .replace)

        conflict.choice = .replaceNewer
        XCTAssertEqual(conflict.transferPolicy(), .skip)

        conflict.choice = .skip
        XCTAssertEqual(conflict.transferPolicy(), .skip)
    }
}
