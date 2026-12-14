import AppKit
import MyFileManagerKit
import QuickLookUI
import SwiftUI

/// The file list is a plain AppKit NSTableView. A SwiftUI List cannot hold
/// 100k rows without measurable scroll cost, and this is the view people
/// spend the day in.
struct FileTableView: NSViewRepresentable {
    let items: [FileItem]
    @Binding var selection: Set<URL>
    let renameToken: Int
    let scrollRequestRow: Int
    let scrollRequestToken: Int
    let onScroll: (Int) -> Void
    let onOpen: (FileItem) -> Void
    let onRename: (FileItem, String) -> Void
    let onRenameUnavailable: () -> Void
    let onDrop: ([URL], FileItem?, Bool) -> Void
    let hiddenColumns: Set<String>
    let showsThumbnails: Bool
    let searchRootURL: URL?
    let onActivate: () -> Void
    let onSwitchPane: () -> Void
    let folderSizes: [URL: Int64]
    let onRequestFolderSize: (FileItem) -> Void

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
        table.onMouseDown = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onActivate()
        }
        table.onSwitchPane = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSwitchPane()
        }
        table.doubleAction = #selector(Coordinator.doubleClickRow)
        table.registerForDraggedTypes([.fileURL])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
        table.onRename = { [weak coordinator = context.coordinator] in
            coordinator?.beginRename()
        }
        table.onOpenSelected = { [weak table, weak coordinator = context.coordinator] in
            guard let table, let coordinator else { return }
            coordinator.openSelection(in: table)
        }
        table.onSpace = { [weak coordinator = context.coordinator] in
            coordinator?.toggleQuickLook()
        }

        addColumn(to: table, id: "name", title: String(localized: "Name"), width: 250, minWidth: 170, alignment: .left)
        addColumn(to: table, id: "location", title: String(localized: "Location"), width: 140, minWidth: 80, alignment: .left)
        addColumn(to: table, id: "size", title: String(localized: "Size"), width: 64, minWidth: 56, alignment: .right)
        addColumn(to: table, id: "modified", title: String(localized: "Date Modified"), width: 112, minWidth: 100, alignment: .left)
        addColumn(to: table, id: "kind", title: String(localized: "Kind"), width: 90, minWidth: 76, alignment: .left)
        addColumn(to: table, id: "tags", title: String(localized: "Tags"), width: 96, minWidth: 80, alignment: .left)
        table.tableColumns.first?.isEditable = true
        table.tableColumns.first { $0.identifier.rawValue == "location" }?.isHidden = searchRootURL == nil
        table.autosaveName = "FileListColumns2"
        table.autosaveTableColumns = true

        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.contentView.postsBoundsChangedNotifications = true
        context.coordinator.tableView = table
        context.coordinator.scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scroll.contentView,
            queue: .main
        ) { [weak coordinator = context.coordinator] _ in
            MainActor.assumeIsolated {
                coordinator?.reportScroll()
            }
        }
        table.quickLook = context.coordinator.quickLook
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let table = coordinator.tableView else { return }
        if coordinator.lastScrollToken != scrollRequestToken {
            coordinator.lastScrollToken = scrollRequestToken
            coordinator.scroll(to: scrollRequestRow)
        }
        if coordinator.folderSizes != folderSizes {
            coordinator.folderSizes = folderSizes
            let rows = table.rows(in: table.visibleRect)
            let sizeIndex = table.tableColumns.firstIndex { $0.identifier.rawValue == "size" }
            if let sizeIndex, rows.length > 0 {
                table.reloadData(forRowIndexes: IndexSet(integersIn: rows.lowerBound..<rows.upperBound), columnIndexes: IndexSet(integer: sizeIndex))
            }
        }
        table.beginUpdates()
        for column in table.tableColumns {
            let id = column.identifier.rawValue
            let hidden: Bool
            if id == "name" {
                hidden = false
            } else if id == "location" {
                hidden = searchRootURL == nil
            } else {
                hidden = hiddenColumns.contains(id)
            }
            column.isHidden = hidden
        }
        table.endUpdates()
        table.headerView?.needsDisplay = true

        if coordinator.lastShowsThumbnails != showsThumbnails {
            coordinator.lastShowsThumbnails = showsThumbnails
            let rows = table.rows(in: table.visibleRect)
            if rows.length > 0, let nameIndex = table.tableColumns.firstIndex(where: { $0.identifier.rawValue == "name" }) {
                table.reloadData(
                    forRowIndexes: IndexSet(integersIn: rows.lowerBound..<rows.upperBound),
                    columnIndexes: IndexSet(integer: nameIndex)
                )
            }
        }
        if coordinator.lastSearchRootURL != searchRootURL {
            coordinator.lastSearchRootURL = searchRootURL
            let rows = table.rows(in: table.visibleRect)
            if rows.length > 0, let locationIndex = table.tableColumns.firstIndex(where: { $0.identifier.rawValue == "location" }) {
                table.reloadData(
                    forRowIndexes: IndexSet(integersIn: rows.lowerBound..<rows.upperBound),
                    columnIndexes: IndexSet(integer: locationIndex)
                )
            }
        }
        if coordinator.items != items {
            let shrank = items.count < coordinator.items.count
            coordinator.items = items
            table.reloadData()
            if shrank {
                // Do not scroll here: NSScrollView accounts for the header a
                // second time and hides the only remaining row.
                coordinator.anchorRow = 0
            }
            // A directory refresh keeps the row the person was looking at; a
            // folder change or tab switch has already moved the anchor.
            if coordinator.anchorRow > 0 {
                coordinator.scroll(to: coordinator.anchorRow)
            }
            coordinator.updateThumbnailVisibility()
        }
        coordinator.applySelection(selection)
        if coordinator.lastRenameToken != renameToken {
            coordinator.lastRenameToken = renameToken
            coordinator.beginRename()
        }
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        if let observer = coordinator.scrollObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        coordinator.scrollObserver = nil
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
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
        var parent: FileTableView
        var items: [FileItem] = []
        var lastShowsThumbnails: Bool
        var lastSearchRootURL: URL?
        private var visibleThumbnailRows = IndexSet()
        weak var tableView: FileTable?
        var lastRenameToken = 0
        var lastScrollToken = -1
        var folderSizes: [URL: Int64] = [:]
        var anchorRow = 0
        var scrollObserver: NSObjectProtocol?
        private var lastReportedRow = -1
        private var isApplyingSelection = false
        private var renamingRow: Int?
        let quickLook = QuickLookController()

        init(_ parent: FileTableView) {
            self.parent = parent
            lastShowsThumbnails = parent.showsThumbnails
            lastSearchRootURL = parent.searchRootURL
        }

        private var isProgrammaticScroll = false

        /// Cancel preview requests for rows that just left the viewport.
        func updateThumbnailVisibility() {
            guard let table = tableView else { return }
            let visible = table.rows(in: table.visibleRect)
            let rows = visible.length > 0
                ? IndexSet(integersIn: visible.lowerBound..<visible.upperBound)
                : IndexSet()
            let leaving = visibleThumbnailRows.subtracting(rows)
            for row in leaving where row < table.numberOfRows {
                if let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileNameCell {
                    cell.cancelThumbnail()
                }
            }
            visibleThumbnailRows = rows
        }

        func scroll(to row: Int) {
            anchorRow = max(row, 0)
            // Row 0 is the natural top of a fresh list. Calling scroll(to:)
            // there makes NSScrollView account for the header twice and hides
            // the first row, so leave the clip alone.
            guard row > 0 else { return }
            isProgrammaticScroll = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard let table = self.tableView, table.numberOfRows > 0 else {
                    self.isProgrammaticScroll = false
                    return
                }
                let target = min(self.anchorRow, table.numberOfRows - 1)
                if let scroll = table.enclosingScrollView {
                    let y = target == 0 ? 0 : max(0, table.rect(ofRow: target).minY - 2)
                    scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.origin.x, y: y))
                    scroll.reflectScrolledClipView(scroll.contentView)
                }
                self.lastReportedRow = target
                self.isProgrammaticScroll = false
            }
        }

        func currentTopRow() -> Int {
            guard let table = tableView else { return 0 }
            let bounds = table.enclosingScrollView?.contentView.bounds ?? table.visibleRect
            let rows = table.rows(in: bounds)
            return rows.location == NSNotFound ? 0 : max(0, rows.location)
        }

        func reportScroll() {
            guard !isProgrammaticScroll else { return }
            let row = currentTopRow()
            anchorRow = row
            updateThumbnailVisibility()
            guard row != lastReportedRow else { return }
            lastReportedRow = row
            parent.onScroll(row)
        }

        func numberOfRows(in tableView: NSTableView) -> Int { items.count }

        // MARK: - Dragging

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard row >= 0, row < items.count else { return nil }
            return items[row].url as NSURL
        }

        func tableView(
            _ tableView: NSTableView,
            draggingSession session: NSDraggingSession,
            sourceOperationMaskFor context: NSDraggingContext
        ) -> NSDragOperation {
            [.copy, .move]
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            let pasteboard = info.draggingPasteboard
            guard pasteboard.canReadObject(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) else { return [] }
            if row >= 0, row < items.count, items[row].isDirectory {
                tableView.setDropRow(row, dropOperation: .on)
            }
            if NSEvent.modifierFlags.contains(.command) {
                return .move
            }
            return .copy
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            let objects = info.draggingPasteboard.readObjects(
                forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]
            ) as? [URL]
            guard let urls = objects, !urls.isEmpty else { return false }

            let target: FileItem?
            if dropOperation == .on, row >= 0, row < items.count, items[row].isDirectory {
                target = items[row]
            } else {
                target = nil
            }
            parent.onDrop(urls, target, NSEvent.modifierFlags.contains(.command))
            return true
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard row >= 0, row < items.count, let identifier = tableColumn?.identifier else { return nil }
            let item = items[row]
            switch identifier.rawValue {
            case "name":
                let cell = nameCell(in: tableView)
                cell.configure(
                    item: item,
                    showsThumbnails: parent.showsThumbnails,
                    isRenaming: renamingRow == row,
                    delegate: self
                )
                return cell
            case "location":
                let cell = textCell(in: tableView, identifier: identifier, alignment: .left)
                cell.textField?.stringValue = locationString(for: item)
                return cell
            case "size":
                let cell = textCell(in: tableView, identifier: identifier, alignment: .right)
                cell.textField?.stringValue = sizeString(for: item)
                return cell
            case "modified":
                let cell = textCell(in: tableView, identifier: identifier, alignment: .left)
                cell.textField?.stringValue = item.modified?.formatted(date: .numeric, time: .shortened) ?? "—"
                return cell
            case "kind":
                let cell = textCell(in: tableView, identifier: identifier, alignment: .left)
                cell.textField?.stringValue = item.displayKind
                return cell
            case "tags":
                let cell = textCell(in: tableView, identifier: identifier, alignment: .left)
                cell.textField?.stringValue = item.tags.isEmpty ? "—" : item.tags.joined(separator: ", ")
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
            if quickLook.panelIsVisible {
                quickLook.urls = selectedURLs(in: table)
                quickLook.refresh()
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

        private func nameCell(in table: NSTableView) -> FileNameCell {
            let identifier = NSUserInterfaceItemIdentifier("FileCell.name")
            if let cell = table.makeView(withIdentifier: identifier, owner: nil) as? FileNameCell {
                return cell
            }
            let cell = FileNameCell()
            cell.identifier = identifier
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            image.imageScaling = .scaleProportionallyDown
            let text = NameTextField(labelWithString: "")
            text.translatesAutoresizingMaskIntoConstraints = false
            text.lineBreakMode = .byTruncatingMiddle
            text.font = .systemFont(ofSize: NSFont.systemFontSize)
            text.isEditable = false
            text.isSelectable = false
            text.drawsBackground = false
            text.isBordered = false
            text.focusRingType = .default
            text.delegate = self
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
            let text = NameTextField(labelWithString: "")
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

        private func locationString(for item: FileItem) -> String {
            guard let root = parent.searchRootURL?.standardizedFileURL else { return "" }
            let rootPath = root.path
            let parentPath = item.url.deletingLastPathComponent().standardizedFileURL.path
            if parentPath == rootPath { return "." }
            let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            if parentPath.hasPrefix(prefix) {
                return String(parentPath.dropFirst(prefix.count))
            }
            return parentPath
        }

        func toggleQuickLook() {
            quickLook.urls = selectedURLs(in: tableView)
            quickLook.toggle()
        }

        // MARK: - Inline rename

        func beginRename() {
            guard let table = tableView else { return }
            let rows = table.selectedRowIndexes
            guard rows.count == 1, let row = rows.first, row < items.count else {
                if rows.count > 1 { parent.onRenameUnavailable() }
                return
            }
            renamingRow = row
            table.window?.makeFirstResponder(table)
            guard
                let cell = table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView,
                let field = cell.textField
            else { return }
            field.isEditable = true
            table.editColumn(0, row: row, with: nil, select: true)


            let name = items[row].name
            let base = items[row].isDirectory ? name : (name as NSString).deletingPathExtension
            let selectLength = base.isEmpty ? (name as NSString).length : (base as NSString).length
            DispatchQueue.main.async { [weak field] in
                guard let editor = field?.currentEditor() as? NSTextView else { return }
                editor.selectedRange = NSRange(location: 0, length: selectLength)
            }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                tableView?.window?.makeFirstResponder(tableView)
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                if let row = renamingRow, row < items.count, let table = tableView {
                    renamingRow = nil
                    (control as? NSTextField)?.isEditable = false
                    control.stringValue = items[row].name
                    table.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
                    table.window?.makeFirstResponder(table)
                }
                return true
            }
            return false
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard
                let table = tableView,
                let field = obj.object as? NSTextField,
                let row = renamingRow
            else { return }
            renamingRow = nil
            field.isEditable = false

            let movement = (obj.userInfo?["NSTextMovement"] as? Int)
                .flatMap(NSTextMovement.init(rawValue:))
            guard row < items.count else { return }
            let item = items[row]

            if movement == .cancel {
                field.stringValue = item.name
                table.reloadData(
                    forRowIndexes: IndexSet(integer: row),
                    columnIndexes: IndexSet(integer: 0)
                )
                return
            }

            let newName = field.stringValue
            guard newName != item.name else { return }
            // Show the existing name until the rename finishes or fails.
            field.stringValue = item.name
            parent.onRename(item, newName)
        }

        private func selectedURLs(in table: NSTableView?) -> [URL] {
            guard let table else { return [] }
            return table.selectedRowIndexes.compactMap { index in
                guard index < items.count else { return nil }
                return items[index].url
            }
        }

        private func sizeString(for item: FileItem) -> String {
            if item.isDirectory {
                if let total = parent.folderSizes[item.id] ?? folderSizes[item.id] {
                    return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                }
                parent.onRequestFolderSize(item)
                return "…"
            }
            guard let size = item.size else { return "—" }
            return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
        }
    }
}

/// Name cell with an asynchronous Quick Look thumbnail. The text fallback and
/// the row geometry stay identical when previews are turned off.
final class FileNameCell: NSTableCellView {
    private var thumbnailTask: Task<Void, Never>?
    private var representedURL: URL?

    func configure(
        item: FileItem,
        showsThumbnails: Bool,
        isRenaming: Bool,
        delegate: NSTextFieldDelegate
    ) {
        thumbnailTask?.cancel()
        thumbnailTask = nil
        representedURL = item.url
        imageView?.image = NSWorkspace.shared.icon(forFile: item.url.path)
        if let field = textField as? NameTextField {
            field.delegate = delegate
        }
        textField?.stringValue = item.name
        textField?.textColor = item.isHidden ? .secondaryLabelColor : .labelColor
        textField?.isEditable = isRenaming
        guard showsThumbnails, ThumbnailService.isEligible(item) else { return }
        let pointSize = CGSize(width: 16, height: 16)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        thumbnailTask = Task { @MainActor [weak self] in
            let image = await ThumbnailService.shared.thumbnail(for: item, pointSize: pointSize, scale: scale)
            guard let self, !Task.isCancelled, self.representedURL == item.url, let image else { return }
            self.imageView?.image = image
        }
    }

    func cancelThumbnail() {
        thumbnailTask?.cancel()
        thumbnailTask = nil
        representedURL = nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            cancelThumbnail()
        }
    }
}

/// Lets clicks and drags pass through the label to the table. The field only
/// takes hit tests while it is the active rename editor.
final class NameTextField: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? {
        isEditable ? super.hitTest(point) : nil
    }
}

final class FileTable: NSTableView {
    var onMouseDown: (() -> Void)?
    var onSwitchPane: (() -> Void)?
    var onRename: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onMouseDown?()
        super.mouseDown(with: event)
    }
    var onOpenSelected: (() -> Void)?
    var onSpace: (() -> Void)?
    var quickLook: QuickLookController?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 36 || event.keyCode == 76 { // Return and keypad Enter
            onRename?()
            return
        }
        if event.keyCode == 125, event.modifierFlags.contains(.command) { // ⌘↓ opens
            onOpenSelected?()
            return
        }
        if event.keyCode == 48, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            onSwitchPane?()
            return
        }
        if event.keyCode == 49 { // Space: Quick Look, matching Finder
            onSpace?()
            return
        }
        super.keyDown(with: event)
    }
}

/// Owns the shared Quick Look panel for the file list. The panel keeps a weak
/// data source, so this object is retained by the coordinator.
@MainActor
final class QuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    var urls: [URL] = []
    private var panel: QLPreviewPanel? { QLPreviewPanel.shared() }

    var panelIsVisible: Bool { QLPreviewPanel.sharedPreviewPanelExists() && (panel?.isVisible ?? false) }

    func toggle() {
        guard let panel else { return }
        if panel.isVisible {
            panel.orderOut(nil)
            return
        }
        guard !urls.isEmpty else {
            NSSound.beep()
            return
        }
        panel.dataSource = self
        panel.delegate = self
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
    }

    func refresh() {
        guard let panel, panel.isVisible else { return }
        panel.reloadData()
        panel.currentPreviewItemIndex = min(panel.currentPreviewItemIndex, max(urls.count - 1, 0))
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        guard index >= 0, index < urls.count else { return nil }
        return urls[index] as NSURL
    }
}
