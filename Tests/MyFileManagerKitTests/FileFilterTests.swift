import Foundation
import Testing

@testable import MyFileManagerKit

struct FileFilterTests {
    @Test func emptyQueryKeepsEverything() {
        let items = [makeItem("Notes.txt"), makeItem("Downloads")]
        #expect(FileFilter.items(items, matching: "  ") == items)
    }

    @Test func matchesNamesCaseInsensitively() {
        let items = [makeItem("Notes.txt"), makeItem("Downloads"), makeItem("Photos")]
        let result = FileFilter.items(items, matching: "down")
        #expect(result.map(\.name) == ["Downloads"])
    }

    @Test func matchesAcrossUnicodeNames() {
        let items = [makeItem("Ärger.md"), makeItem("b.txt")]
        #expect(FileFilter.items(items, matching: "är").map(\.name) == ["Ärger.md"])
    }

    private func makeItem(_ name: String) -> FileItem {
        let url = URL(fileURLWithPath: "/tmp").appendingPathComponent(name)
        return FileItem(
            id: url,
            name: name,
            isDirectory: false,
            isPackage: false,
            isSymbolicLink: false,
            isHidden: false,
            size: 1,
            modified: nil,
            createdAt: nil,
            isUbiquitous: false,
            cloudStatus: .unknown
        )
    }
}
