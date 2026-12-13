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
