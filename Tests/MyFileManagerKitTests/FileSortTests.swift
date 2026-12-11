import Foundation
import XCTest
@testable import MyFileManagerKit

final class FileSortTests: XCTestCase {
    private func item(_ name: String, directory: Bool = false, size: Int64? = nil, modified: Date? = nil) -> FileItem {
        FileItem(
            id: URL(fileURLWithPath: "/tmp/\(name)"),
            name: name,
            isDirectory: directory,
            isPackage: false,
            isSymbolicLink: false,
            isHidden: false,
            size: directory ? nil : (size ?? 0),
            modified: modified,
            createdAt: nil,
            isUbiquitous: false,
            cloudStatus: .unknown
        )
    }

    func testFoldersFirstThenLocalizedName() {
        let items = [item("b.txt"), item("Folder", directory: true), item("a.txt"), item("c.txt")]
        let sorted = FileSort.sorted(items)
        XCTAssertEqual(sorted.map(\.name), ["Folder", "a.txt", "b.txt", "c.txt"])
    }

    func testSizeAndModifiedOrdering() {
        let older = Date(timeIntervalSince1970: 100)
        let newer = Date(timeIntervalSince1970: 200)
        let items = [item("big", size: 300, modified: older), item("small", size: 1, modified: newer)]
        XCTAssertEqual(FileSort.sorted(items, by: .size).map(\.name), ["small", "big"])
        XCTAssertEqual(FileSort.sorted(items, by: .modified, ascending: false).map(\.name), ["small", "big"])
    }

    func testSyntheticBenchmarkListingBuildsAndSorts() {
        let items = FileListBenchmark.syntheticItems(count: 10_000)
        XCTAssertEqual(items.count, 10_000)
        let sorted = FileSort.sorted(items, by: .name)
        XCTAssertEqual(sorted.count, 10_000)
        XCTAssertEqual(sorted.first?.isDirectory, true)
    }
}
