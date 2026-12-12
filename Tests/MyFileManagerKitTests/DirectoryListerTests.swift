import Foundation
import XCTest
@testable import MyFileManagerKit

final class DirectoryListerTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MyFileManagerTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: root.appendingPathComponent("note.txt"))
        try Data("secret".utf8).write(to: root.appendingPathComponent(".hidden"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testListsDirectoryAndSkipsHiddenByDefault() throws {
        let items = try DirectoryLister.items(at: root)
        XCTAssertEqual(Set(items.map(\.name)), ["Folder", "note.txt"])
        XCTAssertEqual(items.first?.name, "Folder", "folders sort before files")
        let note = try XCTUnwrap(items.first { $0.name == "note.txt" })
        XCTAssertFalse(note.isDirectory)
        XCTAssertEqual(note.size, 5)
    }

    func testIncludeHiddenKeepsDotFiles() throws {
        let items = try DirectoryLister.items(at: root, includeHidden: true)
        XCTAssertTrue(items.contains { $0.name == ".hidden" })
    }

    func testRejectsFilesAsFolders() throws {
        XCTAssertThrowsError(try DirectoryLister.items(at: root.appendingPathComponent("note.txt")))
    }
}

final class NamesListingTests: XCTestCase {
    func testNamesReturnsEntriesWithoutSizes() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MFMNames-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.txt", "b.txt", "Folder"] {
            if name == "Folder" {
                try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
            } else {
                try Data("x".utf8).write(to: root.appendingPathComponent(name))
            }
        }
        let names = try DirectoryLister.names(at: root)
        XCTAssertEqual(Set(names.map(\.name)), ["a.txt", "b.txt", "Folder"])
        XCTAssertTrue(names.allSatisfy { $0.size == nil && $0.modified == nil })
        let full = try DirectoryLister.items(at: root)
        XCTAssertEqual(Set(full.map(\.name)), Set(names.map(\.name)))
    }
}

final class FileTagsTests: XCTestCase {
    func testReadsFinderTagsFromExtendedAttribute() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MFMTag-\(UUID().uuidString).txt")
        try Data().write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let plist = try PropertyListSerialization.data(fromPropertyList: ["Red", "Project"], format: .binary, options: 0)
        let result = plist.withUnsafeBytes { raw in
            setxattr(url.path, "com.apple.metadata:_kMDItemUserTags", raw.baseAddress, raw.count, 0, 0)
        }
        XCTAssertEqual(result, 0)
        XCTAssertEqual(FileTags.names(at: url), ["Red", "Project"])
    }
}
