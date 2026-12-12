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
