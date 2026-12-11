import Foundation
import Testing

@testable import MyFileManagerKit

struct BulkDirectoryListerTests {
    @Test func matchesTheFullFidelityLister() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let bulk = try BulkDirectoryLister.items(at: root)
        let full = try DirectoryLister.itemsUsingResourceValues(at: root)

        #expect(Set(bulk.map(\.name)) == Set(full.map(\.name)))
        #expect(bulk.count == full.count)

        for item in bulk where !item.isSymbolicLink {
            let reference = try #require(full.first { $0.name == item.name })
            #expect(item.isDirectory == reference.isDirectory, "\(item.name)")
            #expect(item.isPackage == reference.isPackage, "\(item.name)")
            #expect(item.isHidden == reference.isHidden, "\(item.name)")
            #expect(item.size == reference.size, "\(item.name)")
            let delta = abs((item.modified ?? .distantPast).timeIntervalSince(reference.modified ?? .distantPast))
            #expect(delta < 1, "\(item.name) modified \(delta)s apart")
        }
    }

    @Test func includeHiddenKeepsDotFiles() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let visible = try BulkDirectoryLister.items(at: root)
        let all = try BulkDirectoryLister.items(at: root, includeHidden: true)

        #expect(!visible.contains { $0.name == ".hidden.txt" })
        #expect(all.contains { $0.name == ".hidden.txt" })
        #expect(all.count == visible.count + 1)
    }

    private func makeFixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MyFileManagerBulk-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)

        let oldDate = Date(timeIntervalSince1970: 1_600_000_000)
        func write(_ name: String, bytes: Int) throws {
            let url = root.appendingPathComponent(name)
            try Data(repeating: 0x41, count: bytes).write(to: url)
            try FileManager.default.setAttributes([.modificationDate: oldDate.addingTimeInterval(Double(bytes))], ofItemAtPath: url.path)
        }

        try write("a.txt", bytes: 11)
        try write("Ärger.md", bytes: 7)
        try write(".hidden.txt", bytes: 3)
        try write("no-extension", bytes: 1)

        let folder = root.appendingPathComponent("Folder", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("FolderLink"), withDestinationURL: folder)

        let bundle = root.appendingPathComponent("Thing.app", isDirectory: true)
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)

        return root
    }

    @Test func symlinkedFolderIsBrowsable() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let items = try DirectoryLister.items(at: root)
        let link = try #require(items.first { $0.name == "FolderLink" })
        #expect(link.isSymbolicLink)
        #expect(link.isDirectory)
        #expect(link.isBrowsableDirectory)
    }

    @Test func packageFoldersAreMarked() throws {
        let root = try makeFixture()
        defer { try? FileManager.default.removeItem(at: root) }

        let items = try DirectoryLister.items(at: root)
        let app = try #require(items.first { $0.name == "Thing.app" })
        #expect(app.isDirectory)
        #expect(app.isPackage)
    }
}
