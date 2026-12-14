import AppKit
import Foundation
import MyFileManagerKit
import Observation

/// A tab removed by Close Tab / Close Other Tabs / Close Tabs to the Right.
/// The index lets undo put it back where it was; redo closes the same tab id.
struct ClosedTabRecord {
    let index: Int
    let tab: BrowserTab
}

/// One entry in the window's unified undo history. Tabs and file mutations
/// share a stack so ⌘Z always reverses the most recent visible change.
enum FileUndoAction {
    case closeTabs([ClosedTabRecord])
    case rename(RenamePlan)
    case trash([TrashRecord])

    var actionName: String {
        switch self {
        case .closeTabs:
            return String(localized: "Close Tab")
        case .rename:
            return String(localized: "Rename")
        case .trash:
            return String(localized: "Move to Trash")
        }
    }
}

@MainActor
@Observable
final class AppModel {
    let panes: [PaneState]
    var activePaneIndex = 0
    var activePane: PaneState { panes[activePaneIndex] }

    var currentURL: URL {
        get { activePane.currentURL }
        set { activePane.currentURL = newValue }
    }
    var tabs: [BrowserTab] {
        get { activePane.tabs }
        set { activePane.tabs = newValue }
    }
    var activeTabID: UUID {
        get { activePane.activeTabID }
        set { activePane.activeTabID = newValue }
    }
    var items: [FileItem] {
        get { activePane.items }
        set { activePane.items = newValue }
    }
    var selection: Set<URL> {
        get { activePane.selection }
        set { activePane.selection = newValue }
    }
    var isLoading: Bool {
        get { activePane.isLoading }
        set { activePane.isLoading = newValue }
    }
    var errorMessage: String? {
        get { activePane.errorMessage }
        set { activePane.errorMessage = newValue }
    }
    var sidebarSelection: URL? {
        get { activePane.sidebarSelection }
        set { activePane.sidebarSelection = newValue }
    }
    var history: [URL] {
        get { activePane.history }
        set { activePane.history = newValue }
    }
    var historyIndex: Int {
        get { activePane.historyIndex }
        set { activePane.historyIndex = newValue }
    }
    var showInspector = true
    @ObservationIgnored private let privacyStore = PrivacyStore()
    var bookmarks: [SidebarLocation] = BookmarkStore.load()
    var volumes: [SidebarLocation] = SidebarLocation.volumes
    var folderSizes: [URL: Int64] = [:]
    private var folderSizeTasks: [URL: Task<Void, Never>] = [:]

    var includeHidden: Bool = UserDefaults.standard.bool(forKey: "browse.includeHidden") {
        didSet {
            UserDefaults.standard.set(includeHidden, forKey: "browse.includeHidden")
            reload()
        }
    }

    var hiddenColumns: Set<String> = Set(
        (UserDefaults.standard.string(forKey: "list.hiddenColumns") ?? "")
            .split(separator: ",").map(String.init)
    )

    func requestFolderSize(for item: FileItem) {
        let url = item.id
        guard item.isDirectory, item.size == nil, folderSizes[url] == nil, folderSizeTasks[url] == nil else { return }
        folderSizeTasks[url] = Task.detached(priority: .utility) { [weak self] in
            let total = DirectorySizer.totalAllocatedSize(of: url)
            await MainActor.run {
                guard let self else { return }
                self.folderSizeTasks[url] = nil
                if let total { self.folderSizes[url] = total }
            }
        }
    }

    func toggleColumn(_ id: String) {
        guard id != "name" else { return }
        if hiddenColumns.contains(id) { hiddenColumns.remove(id) } else { hiddenColumns.insert(id) }
        UserDefaults.standard.set(hiddenColumns.sorted().joined(separator: ","), forKey: "list.hiddenColumns")
    }

    var sortKey: FileSortKey = .name {
        didSet { resort() }
    }

    var sortAscending = true {
        didSet { resort() }
    }

    /// Live name filter for the current folder (FR-SRCH-01). Recursive and
    /// content search arrive in later milestones; this is the entry point.
    var searchText: String {
        get { activePane.searchText }
        set {
            guard newValue != activePane.searchText else { return }
            activePane.searchText = newValue
            scheduleSearchUpdate()
        }
    }

    @ObservationIgnored private var searchDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var recursiveSearchTask: Task<Void, Never>?
    @ObservationIgnored private var recursiveSearchHandle: RecursiveSearchHandle?
    @ObservationIgnored private var recursiveSearchGeneration = 0

    /// The query the list is currently filtered by. The text field updates
    /// immediately, while filtering waits for the 150 ms debounce.
    var effectiveSearchText: String {
        activePane.filteredSearchText
    }

    var searchScope: SearchScope {
        get { activePane.searchScope }
        set {
            guard newValue != activePane.searchScope else { return }
            activePane.searchScope = newValue
            searchDebounceTask?.cancel()
            let query = activePane.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            applySearchFilter(query, force: true)
        }
    }

    var isRecursiveSearchActive: Bool {
        isSearching && activePane.searchScope == .subtrees
    }

    var isRecursiveSearching: Bool { activePane.isRecursiveSearching }
    var recursiveScanned: Int { activePane.recursiveScanned }
    var recursiveElapsed: TimeInterval { activePane.recursiveElapsed }
    var recursiveTruncated: Bool { activePane.recursiveTruncated }
    var recursiveError: String? { activePane.recursiveError }

    private func scheduleSearchUpdate() {
        searchDebounceTask?.cancel()
        let query = activePane.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            applySearchFilter("")
            return
        }
        let tabID = activeTabID
        searchDebounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self, self.activeTabID == tabID else { return }
            self.applySearchFilter(self.activePane.searchText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    private func applySearchFilter(_ query: String, force: Bool = false) {
        let wasSearching = !activePane.filteredSearchText.isEmpty
        let willSearch = !query.isEmpty
        if !force, query == activePane.filteredSearchText { return }

        if !wasSearching && willSearch {
            activePane.searchReturnScrollRow = currentScrollRow
        }
        activePane.filteredSearchText = query

        if willSearch, activePane.searchScope == .subtrees {
            startRecursiveSearch(query: query)
        } else {
            stopRecursiveSearch(clearResults: true)
        }
        selection = selection.intersection(Set(visibleItems.map(\.id)))

        if willSearch {
            if !wasSearching || force {
                currentScrollRow = 0
                pendingScrollRow = 0
                requestScroll(0)
            }
            privacyStore.recordSearch(query)
        } else if wasSearching {
            let row = activePane.searchReturnScrollRow ?? 0
            activePane.searchReturnScrollRow = nil
            currentScrollRow = row
            pendingScrollRow = row
            requestScroll(row)
        }
    }

    private func resetSearchForNavigation() {
        searchDebounceTask?.cancel()
        stopRecursiveSearch(clearResults: true)
        activePane.searchText = ""
        activePane.filteredSearchText = ""
        activePane.searchReturnScrollRow = nil
    }

    private func stopRecursiveSearch(clearResults: Bool, clearError: Bool = true) {
        recursiveSearchHandle?.cancel()
        recursiveSearchHandle = nil
        recursiveSearchTask?.cancel()
        recursiveSearchTask = nil
        recursiveSearchGeneration &+= 1
        activePane.isRecursiveSearching = false
        if clearResults {
            activePane.recursiveItems = []
            activePane.recursiveScanned = 0
            activePane.recursiveElapsed = 0
            activePane.recursiveTruncated = false
        }
        if clearError { activePane.recursiveError = nil }
    }

    /// The user asked to stop scanning: keep rows already found, drop the
    /// in-flight enumerator, and stop reporting progress.
    func cancelRecursiveSearch() {
        stopRecursiveSearch(clearResults: false, clearError: false)
    }

    private func startRecursiveSearch(query: String) {
        stopRecursiveSearch(clearResults: true)
        let root = currentURL
        let hidden = includeHidden
        let tabID = activeTabID
        let generation = recursiveSearchGeneration
        activePane.isRecursiveSearching = true
        let handle = RecursiveSearch.start(
            root: root,
            query: query,
            configuration: RecursiveSearchConfiguration(includeHidden: hidden)
        )
        recursiveSearchHandle = handle
        recursiveSearchTask = Task { [weak self] in
            for await event in handle.events {
                guard let self,
                      !Task.isCancelled,
                      self.activeTabID == tabID,
                      self.recursiveSearchGeneration == generation
                else { break }
                switch event {
                case .batch(let batch):
                    self.activePane.recursiveItems.append(contentsOf: batch)
                    self.selection = self.selection.intersection(Set(self.visibleItems.map(\.id)))
                case .progress(let stats):
                    self.activePane.recursiveScanned = stats.scanned
                    self.activePane.recursiveElapsed = stats.elapsed
                    self.activePane.recursiveTruncated = stats.truncated
                case .finished(let stats):
                    self.activePane.isRecursiveSearching = false
                    self.activePane.recursiveScanned = stats.scanned
                    self.activePane.recursiveElapsed = stats.elapsed
                    self.activePane.recursiveTruncated = stats.truncated
                    self.activePane.recursiveItems = FileSort.sorted(
                        self.activePane.recursiveItems,
                        by: self.sortKey,
                        ascending: self.sortAscending
                    )
                    self.selection = self.selection.intersection(Set(self.visibleItems.map(\.id)))
                    self.recursiveSearchHandle = nil
                    self.recursiveSearchTask = nil
                case .failed(let message):
                    self.activePane.isRecursiveSearching = false
                    self.activePane.recursiveError = message
                    self.recursiveSearchHandle = nil
                    self.recursiveSearchTask = nil
                }
            }
        }
    }

    private(set) var focusSearchToken = 0

    /// Incremented by the File menu; the table starts inline editing when it
    /// changes, so the menu and the Return key share one code path.
    var renameRequestToken = 0

    /// Bumped by Go > Go to Folder… (⌘⇧G); the path bar begins editing.
    private(set) var pathBarFocusToken = 0

    /// Bumped whenever the pasteboard changes so Paste/Move menu items
    /// revalidate when files are copied in another app.
    var pasteboardRevision = 0

    var mutation: MutationProgress?
    @ObservationIgnored var mutationTask: Task<Void, Never>?
    @ObservationIgnored var mutationCancellation: MutationCancellation?
    @ObservationIgnored var pendingSelection: URL?

    var isSearching: Bool {
        !activePane.filteredSearchText.isEmpty
    }

    var visibleItems: [FileItem] {
        var result: [FileItem]
        let query = activePane.filteredSearchText
        if !query.isEmpty, activePane.searchScope == .subtrees {
            result = activePane.recursiveItems
        } else {
            result = items
            if !query.isEmpty {
                result = FileFilter.items(result, matching: query)
            }
        }
        if let selectedTag {
            result = result.filter { $0.tags.contains(selectedTag) }
        }
        return result
    }

    var selectedTag: String? {
        get { activePane.selectedTag }
        set {
            guard newValue != activePane.selectedTag else { return }
            activePane.selectedTag = newValue
            selection = selection.intersection(Set(visibleItems.map(\.id)))
            currentScrollRow = 0
            pendingScrollRow = 0
            requestScroll(0)
        }
    }

    var availableTags: [String] {
        var seen = Set<String>()
        return items.flatMap(\.tags).filter { seen.insert($0).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var watcher: DirectoryWatcher?
    private var loadTask: Task<Void, Never>?

    /// The table reports its first visible row; it is saved into the active
    /// tab on a switch and replayed after the new tab's list is laid out.
    var currentScrollRow: Int {
        get { activePane.currentScrollRow }
        set { activePane.currentScrollRow = newValue }
    }
    private(set) var scrollRequestToken = 0
    private(set) var scrollRequestRow = 0
    var pendingScrollRow: Int? {
        get { activePane.pendingScrollRow }
        set { activePane.pendingScrollRow = newValue }
    }

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let start = ProcessInfo.processInfo.environment["APP_START_PATH"]
            .map { URL(fileURLWithPath: $0).standardizedFileURL } ?? home
        panes = [PaneState(url: start)]
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            workspaceCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshVolumes() }
            }
        }
        privacyStore.recordLocation(start.path)
    }

    func refreshVolumes() {
        volumes = SidebarLocation.volumes
    }

    var canAddCurrentFolderToSidebar: Bool {
        let path = currentURL.standardizedFileURL.path
        guard !SidebarLocation.favorites.contains(where: { $0.id.standardizedFileURL.path == path }) else { return false }
        return !bookmarks.contains { $0.id.standardizedFileURL.path == path }
    }

    func addBookmark(_ url: URL? = nil) {
        let standardized = (url ?? currentURL).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: standardized.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { return }
        let path = standardized.path
        guard !SidebarLocation.favorites.contains(where: { $0.id.standardizedFileURL.path == path }),
              !bookmarks.contains(where: { $0.id.standardizedFileURL.path == path }) else { return }
        bookmarks.append(
            SidebarLocation(
                id: standardized,
                name: standardized.lastPathComponent.isEmpty ? standardized.path : standardized.lastPathComponent,
                symbol: "bookmark",
                isBookmark: true
            )
        )
        BookmarkStore.save(bookmarks)
    }

    func removeBookmark(_ url: URL) {
        bookmarks.removeAll { $0.id.standardizedFileURL.path == url.standardizedFileURL.path }
        BookmarkStore.save(bookmarks)
    }

    func renameBookmark(_ url: URL, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = bookmarks.firstIndex(where: { $0.id.standardizedFileURL.path == url.standardizedFileURL.path })
        else { return }
        let bookmark = bookmarks[index]
        bookmarks[index] = SidebarLocation(
            id: bookmark.id,
            name: trimmed,
            symbol: bookmark.symbol,
            detail: bookmark.detail,
            isBookmark: true
        )
        BookmarkStore.save(bookmarks)
    }

    func moveBookmark(_ url: URL, by offset: Int) {
        guard let index = bookmarks.firstIndex(where: { $0.id.standardizedFileURL.path == url.standardizedFileURL.path }) else { return }
        let target = min(max(index + offset, 0), bookmarks.count - 1)
        guard target != index else { return }
        let bookmark = bookmarks.remove(at: index)
        bookmarks.insert(bookmark, at: target)
        BookmarkStore.save(bookmarks)
    }

    func addBookmarkToSidebar() {
        addBookmark(currentURL)
    }

    var canRemoveCurrentFolderFromSidebar: Bool {
        let path = currentURL.standardizedFileURL.path
        return bookmarks.contains { $0.id.standardizedFileURL.path == path }
    }

    func removeCurrentFolderFromSidebar() {
        removeBookmark(currentURL)
    }

    private var currentBookmarkIndex: Int? {
        let path = currentURL.standardizedFileURL.path
        return bookmarks.firstIndex { $0.id.standardizedFileURL.path == path }
    }

    var canRenameCurrentBookmark: Bool { currentBookmarkIndex != nil }
    var canMoveBookmarkUp: Bool { (currentBookmarkIndex ?? 0) > 0 }
    var canMoveBookmarkDown: Bool {
        guard let index = currentBookmarkIndex else { return false }
        return index < bookmarks.count - 1
    }

    func renameCurrentBookmark() {
        guard let index = currentBookmarkIndex else { return }
        let bookmark = bookmarks[index]
        let alert = NSAlert()
        alert.messageText = String(localized: "Rename Bookmark")
        alert.informativeText = String(localized: "The folder itself is not renamed.")
        let field = NSTextField(string: bookmark.name)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle: String(localized: "Rename"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        renameBookmark(bookmark.id, to: field.stringValue)
    }

    func moveBookmark(_ url: URL, to index: Int) {
        guard let source = bookmarks.firstIndex(where: { $0.id.standardizedFileURL.path == url.standardizedFileURL.path }) else { return }
        let bookmark = bookmarks.remove(at: source)
        let target = min(max(index, 0), bookmarks.count)
        bookmarks.insert(bookmark, at: target)
        BookmarkStore.save(bookmarks)
    }

    func moveCurrentBookmark(by offset: Int) {
        guard let index = currentBookmarkIndex else { return }
        moveBookmark(bookmarks[index].id, by: offset)
    }

    var currentFolderName: String {
        currentURL.path == "/" ? String(localized: "Macintosh HD") : currentURL.lastPathComponent
    }

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }
    var selectedItems: [FileItem] { visibleItems.filter { selection.contains($0.id) } }

    var activeTabIndex: Int {
        tabs.firstIndex { $0.id == activeTabID } ?? 0
    }

    func tabTitle(for tab: BrowserTab) -> String {
        let url = tab.id == activeTabID ? currentURL : tab.url
        return url.path == "/" ? String(localized: "Macintosh HD") : url.lastPathComponent
    }

    func newTab() {
        persistActiveTab()
        let tab = BrowserTab(url: currentURL)
        tabs.insert(tab, at: activeTabIndex + 1)
        activate(tab)
    }

    func selectTab(index: Int) {
        guard tabs.indices.contains(index) else { return }
        activate(tabs[index])
    }

    func selectTab(id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }) else { return }
        activate(tab)
    }

    func nextTab(forward: Bool) {
        guard tabs.count > 1 else { return }
        let offset = forward ? 1 : -1
        let index = (activeTabIndex + offset + tabs.count) % tabs.count
        activate(tabs[index])
    }

    func closeTab(id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        if tabs.count == 1 {
            switch LastTabAction.current {
            case .closeWindow:
                NSApp.keyWindow?.performClose(nil)
            case .newTab:
                let tab = BrowserTab(url: currentURL)
                tabs = [tab]
                activeTabID = tab.id
                restore(tab, reload: true)
            }
            return
        }
        let wasActive = id == activeTabID
        if wasActive { persistActiveTab() }
        let closed = tabs.remove(at: index)
        registerCloseUndo([(index, closed)])
        guard wasActive else { return }
        let next = min(index, tabs.count - 1)
        activeTabID = tabs[next].id
        restore(tabs[next], reload: true)
    }

    func closeOtherTabs(keeping id: UUID) {
        guard let tab = tabs.first(where: { $0.id == id }), tabs.count > 1 else { return }
        if id != activeTabID { activate(tab) }
        persistActiveTab()
        let removed = tabs.enumerated().filter { $0.element.id != id }.map { ($0.offset, $0.element) }
        tabs = [tab]
        activeTabID = tab.id
        registerCloseUndo(removed)
    }

    func closeTabsToRight(of id: UUID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }), index + 1 < tabs.count else { return }
        if activeTabIndex > index {
            activeTabID = id
            restore(tabs[index], reload: true)
        }
        let removed = tabs.dropFirst(index + 1).enumerated().map { (index + 1 + $0.offset, $0.element) }
        tabs.removeSubrange((index + 1)...)
        registerCloseUndo(removed)
    }

    /// ⌘Z after closing one or more tabs. Tabs go back at their old positions
    /// and the last one becomes active, matching Finder.
    private func registerCloseUndo(_ removed: [(Int, BrowserTab)]) {
        guard !removed.isEmpty else { return }
        recordUndo(.closeTabs(removed.map { ClosedTabRecord(index: $0.0, tab: $0.1) }))
    }

    func moveTab(id: UUID, to target: UUID) {
        guard id != target,
              let from = tabs.firstIndex(where: { $0.id == id }),
              let to = tabs.firstIndex(where: { $0.id == target })
        else { return }
        persistActiveTab()
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: min(to, tabs.count))
    }

    /// The window's own undo stack. NSWindow.undoManager is nil in a plain
    /// SwiftUI window, and the field editor keeps its own text stack; file and
    /// tab actions share this one so their ordering stays chronological.
    @ObservationIgnored private var undoHistory: [FileUndoAction] = []
    @ObservationIgnored private var redoHistory: [FileUndoAction] = []
    @ObservationIgnored private var undoInFlight = false
    private(set) var undoRevision = 0

    private func bumpUndoRevision() {
        undoRevision &+= 1
    }

    func recordUndo(_ action: FileUndoAction) {
        undoHistory.append(action)
        redoHistory.removeAll()
        bumpUndoRevision()
    }

    /// Used by a redo that was itself an undoable file action: pushing the
    /// inverse must not discard the rest of the redo history.
    func pushUndoAction(_ action: FileUndoAction) {
        undoHistory.append(action)
        bumpUndoRevision()
    }

    func pushRedoAction(_ action: FileUndoAction) {
        redoHistory.append(action)
        bumpUndoRevision()
    }

    func beginFileUndoAction() {
        undoInFlight = true
        bumpUndoRevision()
    }

    func endFileUndoAction() {
        undoInFlight = false
        bumpUndoRevision()
    }

    var canUndo: Bool {
        _ = undoRevision
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canUndo {
            return true
        }
        return mutation == nil && !undoInFlight && !undoHistory.isEmpty
    }

    var canRedo: Bool {
        _ = undoRevision
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canRedo {
            return true
        }
        return mutation == nil && !undoInFlight && !redoHistory.isEmpty
    }

    var undoMenuTitle: String {
        _ = undoRevision
        var title = String(localized: "Undo")
        if let name = undoHistory.last?.actionName { title += " " + name }
        return title
    }

    var redoMenuTitle: String {
        _ = undoRevision
        var title = String(localized: "Redo")
        if let name = redoHistory.last?.actionName { title += " " + name }
        return title
    }

    func performUndo() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canUndo {
            manager.undo()
            return
        }
        guard mutation == nil, !undoInFlight, let action = undoHistory.popLast() else { return }
        switch action {
        case .closeTabs(let closed):
            for record in closed.sorted(by: { $0.index < $1.index }) {
                tabs.insert(record.tab, at: min(record.index, tabs.count))
            }
            if let last = closed.last?.tab { activate(last) }
            redoHistory.append(action)
            bumpUndoRevision()
        case .rename(let plan):
            beginFileUndoAction()
            undoRenameAction(plan, action: action)
        case .trash(let records):
            beginFileUndoAction()
            undoTrashAction(records)
        }
    }

    func performRedo() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canRedo {
            manager.redo()
            return
        }
        guard mutation == nil, !undoInFlight, let action = redoHistory.popLast() else { return }
        switch action {
        case .closeTabs(let closed):
            redoCloseTabs(closed)
            undoHistory.append(action)
            bumpUndoRevision()
        case .rename(let plan):
            beginFileUndoAction()
            redoRenameAction(plan, action: action)
        case .trash(let records):
            beginFileUndoAction()
            redoTrashAction(records)
        }
    }

    private func redoCloseTabs(_ closed: [ClosedTabRecord]) {
        let ids = Set(closed.map(\.tab.id))
        guard let firstIndex = closed.map(\.index).min() else { return }
        let activeWasClosed = ids.contains(activeTabID)
        if activeWasClosed { persistActiveTab() }
        tabs.removeAll { ids.contains($0.id) }
        guard activeWasClosed else { return }
        guard !tabs.isEmpty else {
            let tab = BrowserTab(url: currentURL)
            tabs = [tab]
            activeTabID = tab.id
            restore(tab, reload: true)
            return
        }
        let next = min(firstIndex, tabs.count - 1)
        activeTabID = tabs[next].id
        restore(tabs[next], reload: true)
    }

    func markScroll(_ row: Int) {
        currentScrollRow = row
    }

    private func persistActiveTab() {
        guard let index = tabs.firstIndex(where: { $0.id == activeTabID }) else { return }
        var tab = tabs[index]
        tab.url = currentURL
        tab.history = history
        tab.historyIndex = historyIndex
        tab.selection = selection
        tab.searchText = searchText
        tab.searchScope = searchScope
        tab.selectedTag = selectedTag
        tab.items = items
        tab.scrollRow = currentScrollRow
        tabs[index] = tab
    }

    private func activate(_ tab: BrowserTab) {
        guard tab.id != activeTabID else { return }
        persistActiveTab()
        activeTabID = tab.id
        restore(tab, reload: true)
    }

    private func restore(_ tab: BrowserTab, reload shouldReload: Bool) {
        currentURL = tab.url
        history = tab.history
        historyIndex = tab.historyIndex
        selection = tab.selection
        searchDebounceTask?.cancel()
        stopRecursiveSearch(clearResults: true)
        activePane.searchText = tab.searchText
        activePane.searchScope = tab.searchScope
        activePane.filteredSearchText = tab.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        activePane.searchReturnScrollRow = nil
        let restoredQuery = activePane.filteredSearchText
        if !restoredQuery.isEmpty, activePane.searchScope == .subtrees {
            startRecursiveSearch(query: restoredQuery)
        }
        selectedTag = tab.selectedTag
        items = tab.items
        sidebarSelection = SidebarLocation.match(tab.url)?.id
        errorMessage = nil
        isLoading = false
        currentScrollRow = tab.scrollRow
        pendingScrollRow = tab.scrollRow
        startWatching()
        if shouldReload { reload() }
    }

    private func requestScroll(_ row: Int) {
        scrollRequestRow = row
        scrollRequestToken += 1
    }

    func reload() {
        loadTask?.cancel()
        let url = currentURL
        let hidden = includeHidden
        let bulk = DirectoryLister.usesBulkReader(at: url)
        let tabID = activeTabID
        let key = sortKey
        let ascending = sortAscending
        isLoading = true

        loadTask = Task { [weak self] in
            var showedNames = false
            do {
                if bulk {
                    let firstPaint = try await Task.detached(priority: .userInitiated) {
                        try DirectoryLister.firstPaint(at: url, includeHidden: hidden)
                    }.value
                    guard let self,
                          self.applyListing(firstPaint, tabID: tabID, orderedBy: key, ascending: ascending) else {
                        return
                    }
                    showedNames = true
                    self.isLoading = false
                    self.startWatching()
                }

                let listed = try await Task.detached(priority: .userInitiated) {
                    let items = try DirectoryLister.items(at: url, includeHidden: hidden)
                    if key == .name, ascending { return items }
                    return FileSort.sorted(items, by: key, ascending: ascending)
                }.value
                guard let self,
                      self.applyListing(listed, tabID: tabID, orderedBy: key, ascending: ascending) else {
                    return
                }
                self.isLoading = false
                self.errorMessage = nil

                // Tags cost one xattr per entry. Small folders get them in the
                // background; large ones keep the empty column instead of
                // spending seconds on metadata the user did not ask for.
                if listed.count <= 5_000, listed.contains(where: { $0.tags.isEmpty }) {
                    let tagged = await Task.detached(priority: .utility) {
                        listed.map { $0.tags.isEmpty ? $0.withTags(FileTags.names(at: $0.id)) : $0 }
                    }.value
                    guard !Task.isCancelled, self.activeTabID == tabID else { return }
                    if self.sortKey == .name, self.sortAscending {
                        self.items = tagged
                    } else {
                        self.items = FileSort.sorted(tagged, by: self.sortKey, ascending: self.sortAscending)
                    }
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                if showedNames {
                    // The fast pass is on screen; keep it instead of replacing
                    // a usable list with an error for a metadata failure.
                    return
                }
                self.items = []
                self.isLoading = false
                self.errorMessage = error.localizedDescription
                self.watcher?.stop()
                self.watcher = nil
            }
        }
    }

    private func applyListing(
        _ listed: [FileItem],
        tabID: UUID,
        orderedBy key: FileSortKey,
        ascending: Bool
    ) -> Bool {
        guard !Task.isCancelled, activeTabID == tabID else { return false }
        // The background phase already sorted for the captured sort setting.
        // Only re-sort on the main actor if the user changed it while loading.
        if sortKey == key, sortAscending == ascending {
            items = listed
        } else {
            items = FileSort.sorted(listed, by: sortKey, ascending: sortAscending)
        }
        if let row = pendingScrollRow {
            pendingScrollRow = nil
            requestScroll(row)
        }
        if let pending = pendingSelection {
            pendingSelection = nil
            // Root URLs can differ between symlinked paths (`/tmp` and
            // `/private/tmp`). Match on the normalized path so a reveal after
            // recursive search still selects the file in its parent folder.
            if let found = items.first(where: {
                $0.id.standardizedFileURL.path == pending.standardizedFileURL.path
            }) {
                selection = [found.id]
                if let index = items.firstIndex(where: { $0.id == found.id }) {
                    requestScroll(index)
                }
            }
        }
        selection = selection.intersection(Set(visibleItems.map(\.id)))
        return true
    }

    func focusPathBar() {
        pathBarFocusToken += 1
    }

    func completePath(_ input: String) -> [String] {
        PathCompletion.suggestions(for: input)
    }

    /// Returns false and leaves the current folder untouched when the input is
    /// not an existing folder. The view keeps its editor open for a retry.
    @discardableResult
    func navigate(toPath input: String) -> Bool {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let expanded = (trimmed as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded).standardizedFileURL
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            errorMessage = String(localized: "“\(trimmed)” isn’t a folder.")
            return false
        }
        go(to: url)
        return true
    }

    func copyCurrentPath() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(currentURL.path, forType: .string)
    }

    func openInNewTab(_ url: URL) {
        persistActiveTab()
        let tab = BrowserTab(url: url.standardizedFileURL)
        tabs.insert(tab, at: activeTabIndex + 1)
        activate(tab)
    }

    func go(to url: URL) {
        let target = url.standardizedFileURL
        guard target != currentURL else {
            reload()
            return
        }
        currentURL = target
        currentScrollRow = 0
        pendingScrollRow = 0
        resetSearchForNavigation()
        selectedTag = nil
        history = Array(history.prefix(historyIndex + 1))
        history.append(target)
        historyIndex = history.count - 1
        sidebarSelection = SidebarLocation.match(target)?.id
        privacyStore.recordLocation(target.path)
        selection.removeAll()
        reload()
    }

    func goBack() {
        guard canGoBack else { return }
        historyIndex -= 1
        applyHistory()
    }

    func goForward() {
        guard canGoForward else { return }
        historyIndex += 1
        applyHistory()
    }

    func goUp() {
        let parent = currentURL.deletingLastPathComponent()
        guard parent.path != currentURL.path else { return }
        go(to: parent)
    }

    func open(_ item: FileItem) {
        if isRecursiveSearchActive {
            let parent = item.url.deletingLastPathComponent().standardizedFileURL
            pendingSelection = item.id
            if parent == currentURL {
                resetSearchForNavigation()
                selectedTag = nil
                selection.removeAll()
                currentScrollRow = 0
                pendingScrollRow = 0
                reload()
            } else {
                go(to: parent)
            }
            return
        }
        if item.isBrowsableDirectory {
            go(to: item.url)
        } else {
            NSWorkspace.shared.open(item.url)
        }
    }

    func toggleHidden() {
        includeHidden.toggle()
    }

    func focusSearch() {
        focusSearchToken += 1
    }

    /// Diagnostics are opt-in. Historical locations and search terms are
    /// retained separately; this log only records successful file operations.
    func logOperation(_ entry: String) {
        guard privacyStore.isDiagnosticsEnabled else { return }
        privacyStore.recordOperation(entry)
    }

    func clearSearch() {
        searchText = ""
    }

    func chooseFolderOrFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Open")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var isDirectory: ObjCBool = false
        FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        if isDirectory.boolValue {
            go(to: url)
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    private func applyHistory() {
        currentURL = history[historyIndex]
        currentScrollRow = 0
        pendingScrollRow = 0
        resetSearchForNavigation()
        selectedTag = nil
        sidebarSelection = SidebarLocation.match(currentURL)?.id
        privacyStore.recordLocation(currentURL.path)
        selection.removeAll()
        reload()
    }

    private func resort() {
        items = FileSort.sorted(items, by: sortKey, ascending: sortAscending)
        if isRecursiveSearchActive {
            activePane.recursiveItems = FileSort.sorted(
                activePane.recursiveItems,
                by: sortKey,
                ascending: sortAscending
            )
        }
    }

    private func startWatching() {
        watcher?.stop()
        let watcher = DirectoryWatcher { [weak self] in
            self?.refresh()
        }
        self.watcher = watcher
        watcher.start(url: currentURL)
    }

    /// A filesystem change should update the list without flashing back to the
    /// names-only pass. Keep the old rows on screen until the full listing lands.
    private func refresh() {
        loadTask?.cancel()
        let url = currentURL
        let hidden = includeHidden
        let tabID = activeTabID
        let key = sortKey
        let ascending = sortAscending
        loadTask = Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    let items = try DirectoryLister.items(at: url, includeHidden: hidden)
                    if key == .name, ascending { return items }
                    return FileSort.sorted(items, by: key, ascending: ascending)
                }.value
                guard let self, self.activeTabID == tabID, self.currentURL == url else { return }
                let oldTags = Dictionary(self.items.map { ($0.id, $0.tags) }, uniquingKeysWith: { first, _ in first })
                let merged = listed.map { item in
                    guard item.tags.isEmpty, let tags = oldTags[item.id], !tags.isEmpty else { return item }
                    return item.withTags(tags)
                }
                _ = self.applyListing(merged, tabID: tabID, orderedBy: key, ascending: ascending)
                self.errorMessage = nil
            } catch {
                // A refresh failure keeps the current rows.
            }
        }
    }
}
