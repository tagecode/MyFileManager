import Foundation
import XCTest
@testable import MyFileManagerKit

/// P0 checks that can run without a window. Each test name maps to an ID in
/// `docs/P0-acceptance.md`; `tools/p0-smoke.sh` runs this class first.
final class P0AcceptanceTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MyFileManagerP0-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("ADir"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("ZDir"), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: root.appendingPathComponent("a.txt"))
        try Data(repeating: 0x41, count: 10).write(to: root.appendingPathComponent("b.txt"))
        try Data("hidden".utf8).write(to: root.appendingPathComponent(".hidden"))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"),
            withDestinationURL: root.appendingPathComponent("ADir")
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: P0-BRW-02 metadata

    func testP0_BRW02_metadataFieldsAreComplete() throws {
        let items = try DirectoryLister.items(at: root, includeHidden: true)
        let note = try XCTUnwrap(items.first { $0.name == "a.txt" })
        XCTAssertFalse(note.isDirectory)
        XCTAssertEqual(note.size, 5)
        XCTAssertNotNil(note.modified, "modified date is needed by the list and inspector")
        XCTAssertNotNil(note.createdAt, "creation date is needed by the inspector")

        let hidden = try XCTUnwrap(items.first { $0.name == ".hidden" })
        XCTAssertTrue(hidden.isHidden)

        let folder = try XCTUnwrap(items.first { $0.name == "ADir" })
        XCTAssertTrue(folder.isDirectory)
        XCTAssertNil(folder.size, "folders have no meaningful size")

        let link = try XCTUnwrap(items.first { $0.name == "link" })
        XCTAssertTrue(link.isSymbolicLink)
        XCTAssertTrue(link.isDirectory, "a symlink to a folder must navigate like Finder")
    }

    func testP0_BRW02_hiddenEntriesAreExcludedByDefault() throws {
        let visible = try DirectoryLister.items(at: root)
        XCTAssertFalse(visible.contains { $0.name == ".hidden" })
        let all = try DirectoryLister.items(at: root, includeHidden: true)
        XCTAssertTrue(all.contains { $0.name == ".hidden" })
    }

    func testP0_BRW02_bulkMatchesResourceValuesReference() throws {
        let bulk = try BulkDirectoryLister.items(at: root, includeHidden: true)
        let reference = try DirectoryLister.itemsUsingResourceValues(at: root, includeHidden: true)
        let bulkByName = Dictionary(uniqueKeysWithValues: bulk.map { ($0.name, $0) })

        for expected in reference where !expected.isSymbolicLink {
            let actual = try XCTUnwrap(bulkByName[expected.name], "bulk reader lost \(expected.name)")
            XCTAssertEqual(actual.isDirectory, expected.isDirectory, expected.name)
            XCTAssertEqual(actual.size, expected.size, expected.name)
            XCTAssertEqual(
                actual.modified?.timeIntervalSince1970 ?? 0,
                expected.modified?.timeIntervalSince1970 ?? 0,
                accuracy: 0.01,
                expected.name
            )
        }
    }

    func testP0_BRW02_rejectsAFileAsAFolder() throws {
        XCTAssertThrowsError(try DirectoryLister.items(at: root.appendingPathComponent("a.txt"))) { error in
            guard case DirectoryListerError.notDirectory = error else {
                return XCTFail("expected .notDirectory, got \(error)")
            }
        }
    }

    // MARK: P0-BRW-01 ordering

    func testP0_BRW01_foldersFirstAndStableNameOrder() throws {
        let items = try DirectoryLister.items(at: root)
        let firstFile = try XCTUnwrap(items.firstIndex { !$0.isDirectory })
        XCTAssertFalse(items[..<firstFile].contains { !$0.isDirectory }, "all folders come first")

        let folders = items.filter(\.isDirectory).map(\.name)
        XCTAssertEqual(folders, folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending })

        let again = try DirectoryLister.items(at: root)
        XCTAssertEqual(items.map(\.name), again.map(\.name), "listing order must be deterministic")
    }

    func testP0_BRW01_tiesBreakOnName() {
        let url = URL(fileURLWithPath: "/tmp/MyFileManagerP0")
        let sameDate = Date(timeIntervalSince1970: 1_700_000_000)
        let items = ["b.txt", "a.txt", "c.txt"].map {
            FileItem(
                id: url.appendingPathComponent($0),
                name: $0,
                isDirectory: false,
                isPackage: false,
                isSymbolicLink: false,
                isHidden: false,
                size: 1,
                modified: sameDate,
                createdAt: sameDate,
                isUbiquitous: false,
                cloudStatus: .unknown
            )
        }
        XCTAssertEqual(FileSort.sorted(items, by: .modified).map(\.name), ["a.txt", "b.txt", "c.txt"])
    }

    // MARK: P0-SRCH-01 filtering

    func testP0_SRCH01_filterIsFastAndCorrectOnTenThousandItems() {
        let items = FileListBenchmark.syntheticItems(count: 10_000)
        // First call pays for lazy locale and string tables; the budget is
        // about steady-state typing, so warm up and keep the best sample.
        _ = FileFilter.items(items, matching: "warmup")
        var best = Double.infinity
        var matches: [FileItem] = []
        for _ in 0..<3 {
            let started = Date()
            matches = FileFilter.items(items, matching: "item-0001")
            best = min(best, Date().timeIntervalSince(started))
        }
        XCTAssertFalse(matches.isEmpty)
        XCTAssertLessThan(best, 0.1, "10k filter budget is 100 ms")
    }

    func testP0_SRCH01_caseInsensitiveAndTrimsWhitespace() {
        let item = FileItem(
            id: URL(fileURLWithPath: "/tmp/Report.txt"),
            name: "Report.txt",
            isDirectory: false,
            isPackage: false,
            isSymbolicLink: false,
            isHidden: false,
            size: 1,
            modified: Date(),
            createdAt: Date(),
            isUbiquitous: false,
            cloudStatus: .unknown
        )
        XCTAssertEqual(FileFilter.items([item], matching: "  report  ").count, 1)
    }
}
