import XCTest
@testable import MyFileManagerKit

final class FileMutationTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfm-mutation-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    func testRenameRejectsInvalidNames() throws {
        let item = try makeItem("note.txt")
        for name in ["", "   ", ".", "..", "a/b.txt", "a:b.txt", "a\u{0001}.txt", String(repeating: "a", count: 256)] {
            XCTAssertThrowsError(try FileRenamer.plan(item: item, newName: name), "expected \(name.debugDescription) to fail")
        }
    }

    func testRenameRejectsExistingDestination() throws {
        let source = try makeItem("source.txt")
        _ = try makeItem("taken.txt")
        XCTAssertThrowsError(try FileRenamer.plan(item: source, newName: "taken.txt")) { error in
            guard case FileMutationError.destinationExists = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
    }

    func testRenameMovesFileAndUndoRestoresIt() throws {
        let source = try makeItem("report.txt")
        try Data("hello".utf8).write(to: source.url)
        let plan = try FileRenamer.plan(item: source, newName: "final.txt")
        XCTAssertEqual(plan.destination.lastPathComponent, "final.txt")
        XCTAssertFalse(plan.changesExtension)
        XCTAssertFalse(plan.isCaseOnly)

        try FileRenamer.perform(plan)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.url.path))
        XCTAssertEqual(try String(contentsOf: plan.destination, encoding: .utf8), "hello")

        try FileRenamer.undo(plan)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: plan.destination.path))
    }

    func testRenameFlagsExtensionChanges() throws {
        let file = try makeItem("photo.txt")
        XCTAssertTrue(try FileRenamer.plan(item: file, newName: "photo.md").changesExtension)
        XCTAssertFalse(try FileRenamer.plan(item: file, newName: "photo.TXT").changesExtension)

        let folder = try makeDirectoryItem("folder.old")
        XCTAssertFalse(try FileRenamer.plan(item: folder, newName: "folder.new").changesExtension)
    }

    func testCaseOnlyRenameMovesAndUndoes() throws {
        let source = try makeItem("lower.txt")
        let plan = try FileRenamer.plan(item: source, newName: "LOWER.txt")
        XCTAssertTrue(plan.isCaseOnly)
        try FileRenamer.perform(plan)
        XCTAssertTrue(FileManager.default.fileExists(atPath: plan.destination.path))
        try FileRenamer.undo(plan)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.url.path))
    }

    func testTrashAndRestoreRoundTrip() throws {
        let file = try makeItem("throwaway.txt")
        let record = try FileMutations.trash(file.url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.trashedURL.path))
        XCTAssertEqual(record.originalURL, file.url)

        try FileMutations.restore(record)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.trashedURL.path))
    }

    func testRestoreRefusesToOverwriteAnExistingFile() throws {
        let file = try makeItem("keep.txt")
        let record = try FileMutations.trash(file.url)
        try Data("new".utf8).write(to: file.url)
        XCTAssertThrowsError(try FileMutations.restore(record)) { error in
            guard case FileMutationError.destinationExists = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
        try? FileManager.default.removeItem(at: record.trashedURL)
        try? FileManager.default.removeItem(at: file.url)
    }

    func testDeletePermanentlyRemovesTheItem() throws {
        let file = try makeItem("obsolete.txt")
        try FileMutations.deletePermanently(file.url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.url.path))
    }

    func testProtectedPathsCannotBeDeleted() throws {
        XCTAssertTrue(FileMutations.isProtected(URL(fileURLWithPath: "/")))
        XCTAssertTrue(FileMutations.isProtected(FileManager.default.homeDirectoryForCurrentUser))
        XCTAssertFalse(FileMutations.isProtected(root))
        XCTAssertThrowsError(try FileMutations.deletePermanently(URL(fileURLWithPath: "/"))) { error in
            guard case FileMutationError.protectedItem = error else {
                return XCTFail("unexpected error: \(error)")
            }
        }
    }

    private func makeItem(_ name: String) throws -> FileItem {
        let url = root.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: Data())
        return item(for: url)
    }

    private func makeDirectoryItem(_ name: String) throws -> FileItem {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return item(for: url)
    }

    private func item(for url: URL) -> FileItem {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
        return FileItem(
            id: url,
            name: url.lastPathComponent,
            isDirectory: values?.isDirectory ?? false,
            isPackage: false,
            isSymbolicLink: false,
            isHidden: false,
            size: nil,
            modified: nil,
            createdAt: nil,
            isUbiquitous: false,
            cloudStatus: .local
        )
    }
}
