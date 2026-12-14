import AppKit
import MyFileManagerKit

struct MutationProgress: Equatable {
    var title: String
    var completed: Int
    var total: Int
}

/// Mutable cancellation flag shared between the main actor and the batch loop.
final class MutationCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

@MainActor
extension AppModel {
    private enum DefaultsKey {
        static let confirmBatchTrash = "operations.confirmBatchTrash"
        static let confirmExtensionChange = "operations.confirmExtensionChange"
    }

    // MARK: - Rename

    func requestRename() {
        guard !selection.isEmpty else { return }
        guard selection.count == 1 else {
            showBatchRenameNotice()
            return
        }
        renameRequestToken += 1
    }

    func showBatchRenameNotice() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Batch Rename Isn’t Available Yet")
        alert.informativeText = String(
            localized: "Select one item to rename. Batch rename is planned for v0.5."
        )
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    func rename(_ item: FileItem, to newName: String) {
        guard newName != item.name else { return }
        let plan: RenamePlan
        do {
            plan = try FileRenamer.plan(item: item, newName: newName)
        } catch {
            showRenameError(error)
            reload()
            return
        }

        if plan.changesExtension, shouldConfirmExtensionChange(), !confirmExtensionChange(plan) {
            reload()
            return
        }

        Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try FileRenamer.perform(plan)
                }.value
                self.pendingSelection = plan.destination
                self.recordUndo(.rename(plan))
                self.logOperation("rename \(plan.source.lastPathComponent) -> \(plan.destination.lastPathComponent)")
                self.reload()
            } catch {
                self.showRenameError(error)
                self.reload()
            }
        }
    }

    func undoRenameAction(_ plan: RenamePlan, action: FileUndoAction) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try FileRenamer.undo(plan)
                }.value
                self.pendingSelection = plan.source
                self.pushRedoAction(action)
                self.reload()
            } catch {
                self.pushUndoAction(action)
                self.showRenameError(error)
                self.reload()
            }
            self.endFileUndoAction()
        }
    }

    func redoRenameAction(_ plan: RenamePlan, action: FileUndoAction) {
        Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try FileRenamer.perform(plan)
                }.value
                self.pendingSelection = plan.destination
                self.pushUndoAction(action)
                self.reload()
            } catch {
                self.pushRedoAction(action)
                self.showRenameError(error)
                self.reload()
            }
            self.endFileUndoAction()
        }
    }

    private func showRenameError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename Failed")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }

    private func shouldConfirmExtensionChange() -> Bool {
        UserDefaults.standard.object(forKey: DefaultsKey.confirmExtensionChange) as? Bool ?? true
    }

    private func confirmExtensionChange(_ plan: RenamePlan) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Change the Extension?")
        alert.informativeText = String(
            localized: "“\(plan.source.lastPathComponent)” will become “\(plan.destination.lastPathComponent)”. Apps that rely on the extension may no longer open it."
        )
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    // MARK: - Trash and permanent delete

    func moveSelectionToTrash() {
        let items = selectedItems
        guard !items.isEmpty, mutation == nil else { return }
        if items.count > 1, shouldConfirmBatchTrash(), !confirmTrash(items) { return }
        performTrash(items)
    }

    func deleteSelectionImmediately() {
        let items = selectedItems
        guard !items.isEmpty, mutation == nil else { return }
        guard confirmPermanentDelete(items) else { return }
        performPermanentDelete(items)
    }

    func cancelMutation() {
        mutationCancellation?.cancel()
        mutationTask?.cancel()
    }

    func undoTrashAction(_ records: [TrashRecord]) {
        guard !records.isEmpty else {
            endFileUndoAction()
            return
        }
        let cancellation = MutationCancellation()
        mutationCancellation = cancellation
        mutation = MutationProgress(
            title: String(localized: "Putting Back…"),
            completed: 0,
            total: records.count
        )

        mutationTask = Task { [weak self] in
            var restored: [TrashRecord] = []
            var notRestored: [TrashRecord] = []
            var failures: [String] = []
            for (index, record) in records.enumerated() {
                if cancellation.isCancelled || Task.isCancelled {
                    notRestored.append(contentsOf: records[index...])
                    break
                }
                do {
                    try await Task.detached(priority: .userInitiated) {
                        try FileMutations.restore(record)
                    }.value
                    restored.append(record)
                } catch {
                    notRestored.append(record)
                    failures.append("\(record.originalURL.lastPathComponent): \(error.localizedDescription)")
                }
                self?.advanceMutation(to: index + 1)
            }
            guard let self else { return }
            self.mutationTask = nil
            self.mutationCancellation = nil
            self.mutation = nil
            if !restored.isEmpty { self.pushRedoAction(.trash(restored)) }
            if !notRestored.isEmpty { self.pushUndoAction(.trash(notRestored)) }
            if !failures.isEmpty {
                self.showFailures(
                    title: String(localized: "Some Items Weren’t Put Back"),
                    failures: failures
                )
            }
            self.endFileUndoAction()
            self.reload()
        }
    }

    func redoTrashAction(_ records: [TrashRecord]) {
        guard !records.isEmpty else {
            endFileUndoAction()
            return
        }
        let cancellation = MutationCancellation()
        mutationCancellation = cancellation
        mutation = MutationProgress(
            title: String(localized: "Moving to Trash…"),
            completed: 0,
            total: records.count
        )

        mutationTask = Task { [weak self] in
            var moved: [TrashRecord] = []
            var notMoved: [TrashRecord] = []
            var failures: [String] = []
            for (index, record) in records.enumerated() {
                if cancellation.isCancelled || Task.isCancelled {
                    notMoved.append(contentsOf: records[index...])
                    break
                }
                do {
                    let movedRecord = try await Task.detached(priority: .userInitiated) {
                        try FileMutations.trash(record.originalURL)
                    }.value
                    moved.append(movedRecord)
                } catch {
                    notMoved.append(record)
                    failures.append("\(record.originalURL.lastPathComponent): \(error.localizedDescription)")
                }
                self?.advanceMutation(to: index + 1)
            }
            guard let self else { return }
            self.mutationTask = nil
            self.mutationCancellation = nil
            self.mutation = nil
            if !moved.isEmpty { self.pushUndoAction(.trash(moved)) }
            if !notMoved.isEmpty { self.pushRedoAction(.trash(notMoved)) }
            if !failures.isEmpty {
                self.showFailures(
                    title: String(localized: "Some Items Weren’t Removed"),
                    failures: failures
                )
            }
            self.endFileUndoAction()
            self.reload()
        }
    }

    private func performTrash(_ items: [FileItem]) {
        let cancellation = MutationCancellation()
        mutationCancellation = cancellation
        mutation = MutationProgress(
            title: String(localized: "Moving to Trash…"),
            completed: 0,
            total: items.count
        )

        mutationTask = Task { [weak self] in
            var records: [TrashRecord] = []
            var failures: [String] = []
            for (index, item) in items.enumerated() {
                if cancellation.isCancelled || Task.isCancelled { break }
                do {
                    let record = try await Task.detached(priority: .userInitiated) {
                        try FileMutations.trash(item.url)
                    }.value
                    records.append(record)
                } catch {
                    failures.append("\(item.name): \(error.localizedDescription)")
                }
                self?.advanceMutation(to: index + 1)
            }
            self?.finishMutation(
                failureTitle: String(localized: "Some Items Weren’t Removed"),
                records: records,
                failures: failures,
                cancelled: cancellation.isCancelled,
                registerUndo: true,
                completionLog: records.isEmpty ? nil : "trash \(records.count) item(s)"
            )
        }
    }

    private func performPermanentDelete(_ items: [FileItem]) {
        let cancellation = MutationCancellation()
        mutationCancellation = cancellation
        mutation = MutationProgress(
            title: String(localized: "Deleting…"),
            completed: 0,
            total: items.count
        )

        mutationTask = Task { [weak self] in
            var failures: [String] = []
            for (index, item) in items.enumerated() {
                if cancellation.isCancelled || Task.isCancelled { break }
                do {
                    try await Task.detached(priority: .userInitiated) {
                        try FileMutations.deletePermanently(item.url)
                    }.value
                } catch {
                    failures.append("\(item.name): \(error.localizedDescription)")
                }
                self?.advanceMutation(to: index + 1)
            }
            let removed = items.count - failures.count
            self?.finishMutation(
                failureTitle: String(localized: "Some Items Weren’t Removed"),
                records: [],
                failures: failures,
                cancelled: cancellation.isCancelled,
                registerUndo: false,
                completionLog: removed > 0 ? "delete \(removed) item(s)" : nil
            )
        }
    }

    func advanceMutation(to completed: Int) {
        guard var progress = mutation else { return }
        progress.completed = completed
        mutation = progress
    }

    private func finishMutation(
        failureTitle: String,
        records: [TrashRecord],
        failures: [String],
        cancelled: Bool,
        registerUndo: Bool,
        completionLog: String? = nil
    ) {
        mutationTask = nil
        mutationCancellation = nil
        mutation = nil

        if registerUndo, !records.isEmpty {
            recordUndo(.trash(records))
        }
        if let completionLog {
            logOperation(completionLog)
        }
        if !failures.isEmpty {
            showFailures(title: failureTitle, failures: failures)
        }
        reload()
    }

    // MARK: - Confirmation

    private func shouldConfirmBatchTrash() -> Bool {
        UserDefaults.standard.object(forKey: DefaultsKey.confirmBatchTrash) as? Bool ?? true
    }

    private func confirmTrash(_ items: [FileItem]) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Move \(items.count) Items to Trash?")
        alert.informativeText = confirmationBody(for: items, canUndo: true)
        alert.addButton(withTitle: String(localized: "Move to Trash"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.first?.hasDestructiveAction = true

        let checkbox = NSButton(
            checkboxWithTitle: String(localized: "Don’t ask again for batch moves to the Trash"),
            target: nil,
            action: nil
        )
        checkbox.state = .off
        alert.accessoryView = checkbox

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            if checkbox.state == .on {
                UserDefaults.standard.set(false, forKey: DefaultsKey.confirmBatchTrash)
            }
            return true
        }
        return false
    }

    private func confirmPermanentDelete(_ items: [FileItem]) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = items.count == 1
            ? String(localized: "Delete 1 Item Permanently?")
            : String(localized: "Delete \(items.count) Items Permanently?")
        alert.informativeText = confirmationBody(for: items, canUndo: false)
        alert.addButton(withTitle: String(localized: "Delete"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.first?.hasDestructiveAction = true
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func confirmationBody(for items: [FileItem], canUndo: Bool) -> String {
        var lines: [String] = []
        lines.append(
            canUndo
                ? String(localized: "You can put these items back from the Trash.")
                : String(localized: "This can’t be undone.")
        )

        let bytes = items.compactMap(\.size).reduce(Int64(0), +)
        if bytes > 0 {
            lines.append(String(localized: "Total size: \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"))
        }
        let folders = items.filter(\.isDirectory).count
        if folders > 0 {
            lines.append(String(localized: "Includes \(folders) folders."))
        }
        return lines.joined(separator: "\n")
    }

    func showFailures(title: String, failures: [String]) {
        let alert = NSAlert()
        alert.messageText = title
        let shown = failures.prefix(6).joined(separator: "\n")
        let remaining = failures.count - min(failures.count, 6)
        var message = shown
        if remaining > 0 {
            message += "\n" + String(localized: "and \(remaining) more.")
        }
        alert.informativeText = message
        alert.addButton(withTitle: String(localized: "OK"))
        alert.runModal()
    }
}
