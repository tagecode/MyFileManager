import Foundation
import Testing
@testable import MyFileManagerKit

struct RecursiveSearchTests {
    private func collect(_ handle: RecursiveSearchHandle) async -> (items: [FileItem], last: RecursiveSearchEvent?) {
        var items: [FileItem] = []
        var last: RecursiveSearchEvent?
        for await event in handle.events {
            last = event
            if case .batch(let batch) = event { items.append(contentsOf: batch) }
        }
        return (items, last)
    }

    @Test func findsNestedFilesAndSkipsExcludedFoldersAndSymlinks() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: outside)
        }
        let fm = FileManager.default
        for directory in ["sub", ".git", "node_modules", "Library/Caches"] {
            try fm.createDirectory(at: root.appendingPathComponent(directory), withIntermediateDirectories: true)
        }
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: outside)

        let matching = [
            root.appendingPathComponent("alpha.txt"),
            root.appendingPathComponent("sub/alpha.md"),
            outside.appendingPathComponent("alpha-outside.txt"),
            root.appendingPathComponent(".git/alpha"),
            root.appendingPathComponent("node_modules/alpha"),
            root.appendingPathComponent("Library/Caches/alpha"),
        ]
        for file in matching { try Data("x".utf8).write(to: file) }

        let handle = RecursiveSearch.start(root: root, query: "alpha")
        let result = await collect(handle)
        let names = Set(result.items.map(\.name))
        #expect(names == ["alpha.txt", "alpha.md"])
        if case .finished(let stats) = result.last {
            #expect(stats.matched == 2)
            #expect(!stats.truncated)
        } else {
            Issue.record("expected finished event")
        }
    }

    @Test func capsResultsAndReportsTruncation() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        for index in 0..<5 {
            try Data("x".utf8).write(to: root.appendingPathComponent("match-\(index).txt"))
        }

        let configuration = RecursiveSearchConfiguration(maxResults: 2, batchSize: 1)
        let handle = RecursiveSearch.start(root: root, query: "match", configuration: configuration)
        let result = await collect(handle)
        #expect(result.items.count == 2)
        if case .finished(let stats) = result.last {
            #expect(stats.matched == 2)
            #expect(stats.truncated)
        } else {
            Issue.record("expected finished event")
        }
    }

    @Test func reportsMissingRootAsFailure() async {
        let missing = URL(fileURLWithPath: "/tmp/mfm-missing-\(UUID().uuidString)")
        let handle = RecursiveSearch.start(root: missing, query: "anything")
        var failed = false
        for await event in handle.events {
            if case .failed = event { failed = true }
        }
        #expect(failed)
    }
}
