import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The sidebar is AppKit so a file drag can land on a location. SwiftUI's
/// `List` wraps an NSTableView that never forwards file drags to row drop
/// handlers, and a sidebar that cannot receive drops is not a sidebar.
struct SidebarTable: NSViewRepresentable {
    @Binding var selection: URL?
    let favorites: [SidebarLocation]
    let volumes: [SidebarLocation]
    let bookmarks: [SidebarLocation]
    let tags: [String]
    let selectedTag: String?
    let onSelectTag: (String?) -> Void
    let onDrop: ([URL], URL, Bool) -> Void
    let onRemoveBookmark: (URL) -> Void
    let onMoveBookmark: (URL, Int) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let table = NSTableView()
        table.style = .sourceList
        table.headerView = nil
        table.rowHeight = 28
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.allowsEmptySelection = true
        table.allowsMultipleSelection = false
        table.focusRingType = .none
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.registerForDraggedTypes([.fileURL, Self.bookmarkType])
        table.setDraggingSourceOperationMask(.move, forLocal: true)
        table.setDraggingSourceOperationMask([], forLocal: false)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        context.coordinator.tableView = table
        context.coordinator.rebuildRows()
        return scroll
    }

    static let bookmarkType = NSPasteboard.PasteboardType("com.tagecode.MyFileManager.bookmark")

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.rebuildRows()
        context.coordinator.syncSelection()
    }

    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        var parent: SidebarTable
        weak var tableView: NSTableView?
        private var rows: [Row] = []
        private var isSyncing = false
        private var dropTargetRow: Int?

        init(_ parent: SidebarTable) {
            self.parent = parent
        }

        enum Row {
            case header(String)
            case location(SidebarLocation)
            case tag(String)

            var isHeader: Bool {
                if case .header = self { return true }
                return false
            }
        }

        func rebuildRows() {
            var newRows = [Row.header(String(localized: "Favorites"))]
                + parent.favorites.map(Row.location)
                + [Row.header(String(localized: "Locations"))]
                + parent.volumes.map(Row.location)
            if !parent.bookmarks.isEmpty {
                newRows += [Row.header(String(localized: "Bookmarks"))]
                newRows += parent.bookmarks.map(Row.location)
            }
            if !parent.tags.isEmpty {
                newRows += [Row.header(String(localized: "Tags"))]
                newRows += parent.tags.map(Row.tag)
            }
            guard newRows.count != rows.count
                || zip(newRows, rows).contains(where: { !same($0, $1) })
            else { return }
            rows = newRows
            tableView?.reloadData()
            syncSelection()
        }

        private func same(_ lhs: Row, _ rhs: Row) -> Bool {
            switch (lhs, rhs) {
            case let (.header(a), .header(b)): return a == b
            case let (.location(a), .location(b)): return a == b
            case let (.tag(a), .tag(b)): return a == b
            default: return false
            }
        }

        func syncSelection() {
            guard let table = tableView else { return }
            if let selectedTag = parent.selectedTag,
               let row = rows.firstIndex(where: { if case let .tag(value) = $0 { return value == selectedTag } else { return false } }) {
                if table.selectedRow != row {
                    isSyncing = true
                    table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                    isSyncing = false
                }
                return
            }
            guard let selected = parent.selection,
                  let row = rows.firstIndex(where: { if case let .location(location) = $0 { return location.id == selected } else { return false } })
            else {
                isSyncing = true
                table.deselectAll(nil)
                isSyncing = false
                return
            }
            if table.selectedRow != row {
                isSyncing = true
                table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
                isSyncing = false
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

        func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
            rows.indices.contains(row) && rows[row].isHeader
        }

        func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
            rows.indices.contains(row) && rows[row].isHeader ? 32 : 28
        }

        func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
            !(rows.indices.contains(row) && rows[row].isHeader)
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard rows.indices.contains(row) else { return nil }
            switch rows[row] {
            case let .header(title):
                let cell = SidebarCell(reusableIdentifier: "header")
                cell.showHeader(title)
                return cell
            case let .location(location):
                let cell = SidebarCell(reusableIdentifier: "location")
                cell.show(location)
                if location.isBookmark {
                    cell.menu = bookmarkMenu(for: location)
                }
                return cell
            case let .tag(tag):
                let cell = SidebarCell(reusableIdentifier: "tag")
                cell.showTag(tag)
                return cell
            }
        }

        private func bookmarkMenu(for location: SidebarLocation) -> NSMenu {
            let menu = NSMenu()
            let remove = NSMenuItem(
                title: String(localized: "Remove Bookmark"),
                action: #selector(removeBookmark(_:)),
                keyEquivalent: ""
            )
            remove.target = self
            remove.representedObject = location.id
            menu.addItem(remove)
            return menu
        }

        @objc private func removeBookmark(_ sender: NSMenuItem) {
            guard let url = sender.representedObject as? URL else { return }
            parent.onRemoveBookmark(url)
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncing, let table = tableView else { return }
            let row = table.selectedRow
            guard rows.indices.contains(row) else { return }
            switch rows[row] {
            case let .location(location):
                parent.onSelectTag(nil)
                parent.selection = location.id
            case let .tag(tag):
                parent.onSelectTag(tag)
            case .header:
                break
            }
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard rows.indices.contains(row), case let .location(location) = rows[row], location.isBookmark else { return nil }
            let item = NSPasteboardItem()
            item.setString(String(row), forType: SidebarTable.bookmarkType)
            return item
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
            if let source = info.draggingPasteboard.string(forType: SidebarTable.bookmarkType), Int(source) != nil {
                guard let first = bookmarkRows.first, let last = bookmarkRows.last,
                      row >= first, row <= last + 1 else { return [] }
                tableView.setDropRow(row, dropOperation: .above)
                return .move
            }
            guard info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
            else { return [] }
            let target = targetRow(row: row, dropOperation: dropOperation)
            guard target != nil else { return [] }
            tableView.setDropRow(target ?? row, dropOperation: .on)
            dropTargetRow = target
            return .copy
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            if let sourceString = info.draggingPasteboard.string(forType: SidebarTable.bookmarkType),
               let sourceRow = Int(sourceString),
               rows.indices.contains(sourceRow), case let .location(source) = rows[sourceRow], source.isBookmark {
                var targetIndex = bookmarkRows.filter { $0 < row }.count
                if sourceRow < row { targetIndex -= 1 }
                parent.onMoveBookmark(source.id, max(0, targetIndex))
                return true
            }
            let targetRow = dropTargetRow ?? targetRow(row: row, dropOperation: dropOperation)
            guard let targetRow, rows.indices.contains(targetRow),
                  case let .location(location) = rows[targetRow]
            else { return false }
            guard let urls = info.draggingPasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) as? [URL], !urls.isEmpty else { return false }
            parent.onDrop(urls, location.id, NSEvent.modifierFlags.contains(.command))
            return true
        }

        func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
            dropTargetRow = nil
        }

        private var bookmarkRows: [Int] {
            rows.indices.filter { if case let .location(location) = rows[$0] { return location.isBookmark } else { return false } }
        }

        private func targetRow(row: Int, dropOperation: NSTableView.DropOperation) -> Int? {
            if dropOperation == .on, rows.indices.contains(row), !rows[row].isHeader {
                return row
            }
            // A drop between rows goes to the nearest location above it.
            var candidate = min(row - 1, rows.count - 1)
            while candidate >= 0 {
                if !rows[candidate].isHeader { return candidate }
                candidate -= 1
            }
            return nil
        }
    }
}

private final class SidebarCell: NSTableCellView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        if hit is NSTextField || hit is NSImageView { return self }
        return hit
    }

    private let icon = NSImageView()
    private let title = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    init(reusableIdentifier: String) {
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier(reusableIdentifier)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown
        title.translatesAutoresizingMaskIntoConstraints = false
        title.lineBreakMode = .byTruncatingTail
        detail.translatesAutoresizingMaskIntoConstraints = false
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .right
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(icon)
        addSubview(title)
        addSubview(detail)
        imageView = icon
        textField = title
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 7),
            title.trailingAnchor.constraint(lessThanOrEqualTo: detail.leadingAnchor, constant: -6),
            title.centerYAnchor.constraint(equalTo: centerYAnchor),
            detail.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            detail.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { nil }

    func showHeader(_ text: String) {
        icon.isHidden = true
        detail.isHidden = true
        title.stringValue = text
        title.font = .systemFont(ofSize: 11, weight: .semibold)
        title.textColor = .secondaryLabelColor
    }

    func showTag(_ tag: String) {
        icon.isHidden = false
        detail.isHidden = true
        icon.image = NSImage(systemSymbolName: "tag.fill", accessibilityDescription: nil)
        icon.contentTintColor = .controlAccentColor
        title.stringValue = tag
        title.font = .systemFont(ofSize: 13)
        title.textColor = .labelColor
    }

    func show(_ location: SidebarLocation) {
        icon.isHidden = false
        detail.isHidden = location.detail == nil
        detail.stringValue = location.detail ?? ""
        icon.image = NSImage(systemSymbolName: location.symbol, accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor
        title.stringValue = location.name
        title.font = .systemFont(ofSize: 13)
        title.textColor = .labelColor
    }
}