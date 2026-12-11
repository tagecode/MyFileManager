import AppKit
import MyFileManagerKit
import SwiftUI

/// The file list is a plain AppKit NSTableView. A SwiftUI List cannot hold
/// 100k rows without measurable scroll cost, and this is the view people
/// spend the day in.
struct FileTableView: NSViewRepresentable {
    let items: [FileItem]
    @Binding var selection: Set<URL>
    let onOpen: (FileItem) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = FileTable()
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 24
        table.intercellSpacing = NSSize(width: 8, height: 2)
        table.allowsMultipleSelection = true
        table.allowsEmptySelection = true
        table.headerView = NSTableHeaderView()
        table.style = .fullWidth
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.dataSource = context.coordinator
        table.delegate = context.coordinator
        table.target = context.coordinator
        table.doubleAction = #selector(Coordinator.doubleClickRow)
        table.onReturn = { [weak table, weak coordinator = context.coordinator] in
            guard let table, let coordinator else { return }
            coordinator.openSelection(in: table)
        }

        addColumn(to: table, id: "name", title: "名称", width: 380, minWidth: 220, alignment: .left)
        addColumn(to: table, id: "size", title: "大小", width: 90, minWidth: 70, alignment: .right)
        addColumn(to: table, id: "modified", title: "修改日期", width: 150, minWidth: 120, alignment: .left)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        context.coordinator.tableView = table
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let table = coordinator.tableView else { return }
        if coordinator.items != items {
            coordinator.items = items
            table.reloadData()
        }
        coordinator.applySelection(selection)
    }

    private func addColumn(
        to table: NSTableView,
        id: String,
        title: String,
        width: CGFloat,
        minWidth: CGFloat,
        alignment: NSTextAlignment
    ) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
        column.title = title
        column.width = width
        column.minWidth = minWidth
        column.resizingMask = .autoresizingMask
        column.headerCell.alignment = alignment
        table.addTableColumn(column)
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: FileTableView
        var items: [FileItem] = []
        weak var tableView: FileTable?
        private var isApplyingSelection = false

        init(_ parent: FileTableView) {
            self.parent = parent
        }

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row >= 0, row < items.count, let identifier = tableColumn?.identifier else { return nil }
            let item = items[row]
            switch identifier.rawValue {
            case "name":
                let cell = nameCell(in: tableView)
                cell.imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
                cell.textField?.stringValue = item.name
                cell.textField?.textColor = item.isHidden ? .secondaryLabelColor : .labelColor
                return cell
            case "size":
                let cell = textCell(in: tableView, identifier: identifier, alignment: .right)
                cell.textField?.stringValue = sizeString(for: item)
                return cell
            case "modified":
                let cell = textCell(in: tableView, identifier: identifier, alignment: .left)
                cell.textField?.stringValue = item.modified?.formatted(date: .abbreviated, time: .shortened) ?? "—"
                return cell
            default:
                return nil
            }
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isApplyingSelection, let table = notification.object as? NSTableView else { return }
            let ids = Set(table.selectedRowIndexes.compactMap { index -> URL? in
                guard index < items.count else { return nil }
                return items[index].id
            })
            if parent.selection != ids {
                parent.selection = ids
            }
        }

        func applySelection(_ selection: Set<URL>) {
            guard let table = tableView else { return }
            let rows = IndexSet(items.indices.filter { selection.contains(items[$0].id) })
            guard table.selectedRowIndexes != rows else { return }
            isApplyingSelection = true
            table.selectRowIndexes(rows, byExtendingSelection: false)
            isApplyingSelection = false
        }

        @objc func doubleClickRow() {
            guard let table = tableView, table.clickedRow >= 0, table.clickedRow < items.count else { return }
            parent.onOpen(items[table.clickedRow])
        }

        func openSelection(in table: NSTableView) {
            guard table.selectedRow >= 0, table.selectedRow < items.count else { return }
            parent.onOpen(items[table.selectedRow])
        }

        private func nameCell(in table: NSTableView) -> NSTableCellView {
            let identifier = NSUserInterfaceItemIdentifier("FileCell.name")
            if let cell = table.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView {
                return cell
            }
            let cell = NSTableCellView()
            cell.identifier = identifier
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.imageScaling = .scaleProportionallyDown
            let text = NSTextField(labelWithString: "")
            text.translatesAutoresizingMaskIntoConstraints = false
            text.lineBreakMode = .byTruncatingMiddle
            text.font = .systemFont(ofSize: NSFont.systemFontSize)
            cell.addSubview(image)
            cell.addSubview(text)
            cell.imageView = image
            cell.textField = text
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                image.heightAnchor.constraint(equalToConstant: 16),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }

        private func textCell(
            in table: NSTableView,
            identifier: NSUserInterfaceItemIdentifier,
            alignment: NSTextAlignment
        ) -> NSTableCellView {
            if let cell = table.makeView(withIdentifier: identifier, owner: nil) as? NSTableCellView {
                return cell
            }
            let cell = NSTableCellView()
            cell.identifier = identifier
            let text = NSTextField(labelWithString: "")
            text.translatesAutoresizingMaskIntoConstraints = false
            text.alignment = alignment
            text.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            text.textColor = .secondaryLabelColor
            text.lineBreakMode = .byTruncatingTail
            cell.addSubview(text)
            cell.textField = text
            NSLayoutConstraint.activate([
                text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }

        private func sizeString(for item: FileItem) -> String {
            if item.isDirectory { return "—" }
            guard let size = item.size else { return "—" }
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
    }
}

final class FileTable: NSTableView {
    var onReturn: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { // Return and keypad Enter
            onReturn?()
            return
        }
        super.keyDown(with: event)
    }
}
