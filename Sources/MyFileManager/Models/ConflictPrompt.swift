import AppKit
import MyFileManagerKit

/// A compact, one-shot decision panel for a batch of name conflicts. A single
/// answer applies to the whole batch, so a 1,000-file paste never opens 1,000
/// dialogs.
@MainActor
enum ConflictPrompt {
    struct Outcome {
        let policy: TransferConflictPolicy
        let backupReplaced: Bool
    }

    static func resolve(
        _ conflicts: [ConflictResolution],
        destination: URL
    ) -> Outcome? {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = conflicts.count == 1
            ? String(localized: "1 item already exists")
            : String(format: String(localized: "%lld items already exist"), conflicts.count)

        var lines = [
            String(localized: "Choose how to handle the existing items."),
            destination.path
        ]
        for conflict in conflicts.prefix(4) {
            let type = conflict.isDirectory ? String(localized: "Folder") : String(localized: "File")
            let sourceSize = sizeText(conflict.sourceSize)
            let destinationSize = sizeText(conflict.destinationSize)
            lines.append(
                "\(conflict.source.lastPathComponent) — \(type) · \(sourceSize) → \(destinationSize)"
            )
        }
        if conflicts.count > 4 {
            lines.append(String(format: String(localized: "and %lld more."), conflicts.count - 4))
        }
        alert.informativeText = lines.joined(separator: "\n")

        alert.addButton(withTitle: String(localized: "Keep Both"))
        alert.addButton(withTitle: String(localized: "Replace"))
        alert.addButton(withTitle: String(localized: "Skip"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.buttons.last?.keyEquivalent = "\u{1b}"

        let backup = NSButton(
            checkboxWithTitle: String(localized: "Move replaced items to the Trash"),
            target: nil,
            action: nil
        )
        backup.state = .on
        alert.accessoryView = backup

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return Outcome(policy: .keepBoth, backupReplaced: false)
        case .alertSecondButtonReturn:
            return Outcome(policy: .replace, backupReplaced: backup.state == .on)
        case .alertThirdButtonReturn:
            return Outcome(policy: .skip, backupReplaced: false)
        default:
            return nil
        }
    }

    private static func sizeText(_ bytes: Int64?) -> String {
        guard let bytes else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
