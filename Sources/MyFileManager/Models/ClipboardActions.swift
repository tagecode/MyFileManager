import AppKit
import MyFileManagerKit

/// File URLs on the pasteboard, plus our own cut marker. Other apps see a
/// normal file copy; only this app turns the marker into a move.
struct FileClipboardPayload {
    let urls: [URL]
    let isCut: Bool
}

@MainActor
extension AppModel {
    static let cutPasteboardType = NSPasteboard.PasteboardType("com.tagecode.MyFileManager.cut")

    var orderedSelection: [FileItem] {
        visibleItems.filter { selection.contains($0.url) }
    }

    func selectAll() {
        selection = Set(visibleItems.map(\.url))
    }

    var canPasteFiles: Bool {
        _ = pasteboardRevision
        return NSPasteboard.general.canReadObject(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
    }

    func copySelection() {
        writeSelectionToPasteboard(cut: false)
    }

    func cutSelection() {
        writeSelectionToPasteboard(cut: true)
    }

    func duplicateSelection() {
        transfer(orderedSelection.map(\.url), to: currentURL, style: .duplicate)
    }

    func paste() {
        paste(move: false)
    }

    func copySelection(to directory: URL) {
        transfer(orderedSelection.map(\.url), to: directory, style: .copy)
    }

    func moveSelection(to directory: URL) {
        transfer(orderedSelection.map(\.url), to: directory, style: .move)
    }

    func paste(move: Bool) {
        guard let payload = readClipboard() else { return }
        transfer(
            payload.urls,
            to: currentURL,
            style: (move || payload.isCut) ? .move : .copy,
            clearCutClipboard: payload.isCut
        )
    }

    /// Finder and other apps can drop files onto the list or the sidebar.
    func importItems(_ urls: [URL], into destination: URL, move: Bool) {
        transfer(urls, to: destination, style: move ? .move : .copy)
    }

    private func writeSelectionToPasteboard(cut: Bool) {
        let urls = orderedSelection.map(\.url)
        guard !urls.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
        if cut {
            pasteboard.setString("1", forType: Self.cutPasteboardType)
        }
        pasteboardRevision += 1
    }

    /// Called when the app becomes active, because AppKit has no pasteboard
    /// change notification to observe.
    func refreshPasteboardState() {
        pasteboardRevision += 1
    }

    private func readClipboard() -> FileClipboardPayload? {
        let pasteboard = NSPasteboard.general
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        guard let urls = objects, !urls.isEmpty else { return nil }
        return FileClipboardPayload(
            urls: urls,
            isCut: pasteboard.string(forType: Self.cutPasteboardType) != nil
        )
    }

    private func transfer(
        _ urls: [URL],
        to directory: URL,
        style: TransferStyle,
        clearCutClipboard: Bool = false
    ) {
        guard mutation == nil, !urls.isEmpty else { return }

        if style == .copy {
            Task { [weak self] in
                await TransferCenter.shared.enqueueResolved(urls, to: directory)
                _ = self
            }
            return
        }

        let cancellation = MutationCancellation()
        mutationCancellation = cancellation
        mutation = MutationProgress(title: transferTitle(for: style), completed: 0, total: urls.count)

        mutationTask = Task { [weak self] in
            var destinations: [URL] = []
            var failures: [String] = []
            for (index, source) in urls.enumerated() {
                if cancellation.isCancelled || Task.isCancelled { break }
                do {
                    let destination = try await Task.detached(priority: .userInitiated) { () throws -> URL? in
                        let sourceParent = source.deletingLastPathComponent().standardizedFileURL
                        if style == .move, sourceParent.path == directory.standardizedFileURL.path {
                            return nil // Already here; Finder treats this as a no-op.
                        }
                        let destination = try FileTransfer.destination(
                            for: source,
                            in: directory,
                            style: style
                        )
                        try FileTransfer.perform(source: source, destination: destination, style: style)
                        return destination
                    }.value
                    if let destination {
                        destinations.append(destination)
                    }
                } catch {
                    failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
                }
                self?.advanceMutation(to: index + 1)
            }

            guard let self else { return }
            self.mutationTask = nil
            self.mutationCancellation = nil
            self.mutation = nil
            if let first = destinations.first {
                self.pendingSelection = first
            }
            if !destinations.isEmpty {
                let name = switch style {
                case .copy: "copy"
                case .move: "move"
                case .duplicate: "duplicate"
                }
                self.logOperation("\(name) \(destinations.count) item(s)")
            }
            if clearCutClipboard, failures.isEmpty {
                NSPasteboard.general.clearContents()
                self.pasteboardRevision += 1
            }
            if !failures.isEmpty {
                self.showFailures(
                    title: String(localized: "Some Items Weren’t Transferred"),
                    failures: failures
                )
            }
            self.reload()
        }
    }

    private func transferTitle(for style: TransferStyle) -> String {
        switch style {
        case .copy: return String(localized: "Copying…")
        case .move: return String(localized: "Moving…")
        case .duplicate: return String(localized: "Duplicating…")
        }
    }
}
