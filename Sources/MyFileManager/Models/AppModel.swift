import AppKit
import Foundation
import MyFileManagerKit
import Observation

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
            selection = selection.intersection(Set(visibleItems.map(\.id)))
            currentScrollRow = 0
            pendingScrollRow = 0
            requestScroll(0)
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
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var visibleItems: [FileItem] {
        var result = items
        if let selectedTag {
            result = result.filter { $0.tags.contains(selectedTag) }
        }
        if !searchText.isEmpty {
            result = FileFilter.items(result, matching: searchText)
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
    var selectedItems: [FileItem] { items.filter { selection.contains($0.id) } }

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
        let manager = tabUndoManager
        manager.registerUndo(withTarget: self) { model in
            for (index, tab) in removed.sorted(by: { $0.0 < $1.0 }) {
                model.tabs.insert(tab, at: min(index, model.tabs.count))
            }
            if let last = removed.last?.1 { model.activate(last) }
        }
        manager.setActionName(String(localized: "Close Tab"))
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

    /// Tabs keep their own undo stack: NSWindow.undoManager is nil in a plain
    /// SwiftUI window, and text editing still needs the field editor's stack.
    @ObservationIgnored let tabUndoManager = UndoManager()

    var canUndo: Bool {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canUndo {
            return true
        }
        return tabUndoManager.canUndo
    }

    var canRedo: Bool {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canRedo {
            return true
        }
        return tabUndoManager.canRedo
    }

    func performUndo() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canUndo {
            manager.undo()
            return
        }
        tabUndoManager.undo()
    }

    func performRedo() {
        if let text = NSApp.keyWindow?.firstResponder as? NSTextView,
           let manager = text.undoManager, manager.canRedo {
            manager.redo()
            return
        }
        tabUndoManager.redo()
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
        searchText = tab.searchText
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
        isLoading = true

        loadTask = Task { [weak self] in
            var showedNames = false
            do {
                if bulk {
                    let names = try await Task.detached(priority: .userInitiated) {
                        try DirectoryLister.names(at: url, includeHidden: hidden)
                    }.value
                    let firstPaint = FileSort.sortedForFirstPaint(names)
                    guard let self, self.applyListing(firstPaint, tabID: tabID) else { return }
                    showedNames = true
                    self.isLoading = false
                    self.startWatching()
                }

                let listed = try await Task.detached(priority: .userInitiated) {
                    try DirectoryLister.items(at: url, includeHidden: hidden)
                }.value
                guard let self, self.applyListing(listed, tabID: tabID) else { return }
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

    private func applyListing(_ listed: [FileItem], tabID: UUID) -> Bool {
        guard !Task.isCancelled, activeTabID == tabID else { return false }
        // Both readers already return folders-first, name-ascending order;
        // sorting 100k names again costs more than the listing itself.
        if sortKey == .name, sortAscending {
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
            if items.contains(where: { $0.id == pending }) {
                selection = [pending]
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
        searchText = ""
        selectedTag = nil
        history = Array(history.prefix(historyIndex + 1))
        history.append(target)
        historyIndex = history.count - 1
        sidebarSelection = SidebarLocation.match(target)?.id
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
        searchText = ""
        selectedTag = nil
        sidebarSelection = SidebarLocation.match(currentURL)?.id
        selection.removeAll()
        reload()
    }

    private func resort() {
        items = FileSort.sorted(items, by: sortKey, ascending: sortAscending)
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
        loadTask = Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    try DirectoryLister.items(at: url, includeHidden: hidden)
                }.value
                guard let self, self.activeTabID == tabID, self.currentURL == url else { return }
                let oldTags = Dictionary(self.items.map { ($0.id, $0.tags) }, uniquingKeysWith: { first, _ in first })
                let merged = listed.map { item in
                    guard item.tags.isEmpty, let tags = oldTags[item.id], !tags.isEmpty else { return item }
                    return item.withTags(tags)
                }
                _ = self.applyListing(merged, tabID: tabID)
                self.errorMessage = nil
            } catch {
                // A refresh failure keeps the current rows.
            }
        }
    }
}
