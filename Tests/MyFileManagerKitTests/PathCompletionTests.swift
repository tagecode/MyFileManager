import Foundation
import Testing
@testable import MyFileManagerKit

@Suite("PathCompletion")
struct PathCompletionTests {
    @Test("Completes folders with spaces, Chinese and emoji")
    func unicodeFolders() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfm-complete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let cjk = "\u{4E2D}\u{6587}\u{76EE}\u{5F55}"
        for name in ["A dir", cjk, "emoji 🐟", "plain"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        try Data().write(to: root.appendingPathComponent("file.txt"))

        let results = PathCompletion.suggestions(for: root.path + "/")
        #expect(results.count == 4)
        #expect(results.contains { $0.hasSuffix("/A dir/") })
        #expect(results.contains { $0.hasSuffix("/\(cjk)/") })
        #expect(results.contains { $0.hasSuffix("/emoji 🐟/") })
        #expect(!results.contains { $0.hasSuffix("/file.txt/") })
    }

    @Test("Filters by the last partial component")
    func partialPrefix() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfm-complete-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["alpha", "beta", "alphabet"] {
            try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
        }
        let results = PathCompletion.suggestions(for: root.path + "/alph")
        #expect(results.count == 2)
        #expect(results.allSatisfy { $0.hasSuffix("/") && $0.contains("alph") })
    }
}
