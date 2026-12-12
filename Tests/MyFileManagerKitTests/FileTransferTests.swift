import Foundation
import Testing
@testable import MyFileManagerKit

@Suite("File transfer")
struct FileTransferTests {
    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("mfm-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func write(_ name: String, in directory: URL, contents: String = "x") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    @Test func copyKeepsTheOriginalAndUsesTheRequestedName() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try write("alpha.txt", in: root)
        let target = root.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let destination = try FileTransfer.destination(for: source, in: target, style: .copy)
        #expect(destination.lastPathComponent == "alpha.txt")
        try FileTransfer.perform(source: source, destination: destination, style: .copy)
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func sameDirectoryCopyAddsANumber() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try write("alpha.txt", in: root)

        let destination = try FileTransfer.destination(for: source, in: root, style: .copy)
        #expect(destination.lastPathComponent == "alpha 2.txt")
        try FileTransfer.perform(source: source, destination: destination, style: .copy)
        let again = try FileTransfer.destination(for: source, in: root, style: .copy)
        #expect(again.lastPathComponent == "alpha 3.txt")
    }

    @Test func duplicateUsesTheCopySuffix() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try write("alpha.txt", in: root)

        let destination = try FileTransfer.destination(for: source, in: root, style: .duplicate)
        #expect(destination.lastPathComponent == "alpha copy.txt")
        try FileTransfer.perform(source: source, destination: destination, style: .duplicate)
        let again = try FileTransfer.destination(for: source, in: root, style: .duplicate)
        #expect(again.lastPathComponent == "alpha copy 2.txt")
    }

    @Test func folderCopyKeepsItsNameAndContents() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = try write("one.md", in: folder)

        let destination = try FileTransfer.destination(for: folder, in: root, style: .copy)
        #expect(destination.lastPathComponent == "notes 2")
        try FileTransfer.perform(source: folder, destination: destination, style: .copy)
        #expect(FileManager.default.fileExists(atPath: destination.appendingPathComponent("one.md").path))
    }

    @Test func moveRemovesTheSource() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try write("alpha.txt", in: root)
        let target = root.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let destination = try FileTransfer.destination(for: source, in: target, style: .move)
        try FileTransfer.perform(source: source, destination: destination, style: .move)
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func moveIntoItsCurrentFolderIsRejected() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try write("alpha.txt", in: root)

        #expect(throws: FileTransferError.self) {
            try FileTransfer.perform(source: source, destination: source, style: .move)
        }
    }

    @Test func copyingAFolderInsideItselfIsRejected() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        #expect(throws: FileTransferError.self) {
            try FileTransfer.perform(
                source: folder,
                destination: folder.appendingPathComponent("inner", isDirectory: true),
                style: .copy
            )
        }
    }

    @Test func movingAFolderInsideItselfIsRejected() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("notes", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        #expect(throws: FileTransferError.self) {
            try FileTransfer.perform(
                source: folder,
                destination: folder.appendingPathComponent("inner", isDirectory: true),
                style: .move
            )
        }
    }
}
