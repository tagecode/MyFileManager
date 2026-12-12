import AppKit
import Foundation
import MyFileManagerKit
import Observation

@MainActor
@Observable
final class AppModel {
    var currentURL: URL
    private(set) var tabs: [BrowserTab]
    private(set) var activeTabID: UUID
    var items: [FileItem] = []
    var selection: Set<URL> = []
    var isLoading = false
    var errorMessage: String?
    var showInspector = true
    var sidebarSelection: URL?
    private(set) var history: [URL]
    private(set) var historyIndex: Int

    var includeHidden: Bool = UserDefaults.standard.bool(forKey: "browse.includeHidden") {
        didSet {
            UserDefaults.standard.set(includeHidden, forKey: "browse.includeHidden")
            reload()
        }
    }

    var sortKey: FileSortKey = .name {
        didSet { resort() }
    }

    var sortAscending = true {
        didSet { resort() }
    }

    /// Live name filter for the current folder (FR-SRCH-01). Recursive and
    /// content search arrive in later milestones; this is the entry point.
    var searchText: String = "" {
        didSet {
            guard searchText != oldValue else { return }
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
        FileFilter.items(items, matching: searchText)
    }

    private var watcher: DirectoryWatcher?
    private var loadTask: Task<Void, Never>?

    /// The table reports its first visible row; it is saved into the active
    /// tab on a switch and replayed after the new tab's list is laid out.
    @ObservationIgnored var currentScrollRow = 0
    private(set) var scrollRequestToken = 0
    private(set) var scrollRequestRow = 0
    @ObservationIgnored private var pendingScrollRow: Int?

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let start = ProcessInfo.processInfo.environment["APP_START_PATH"]
            .map { URL(fileURLWithPath: $0).standardizedFileURL } ?? home
        currentURL = start
        history = [start]
        historyIndex = 0
        sidebarSelection = SidebarLocation.match(start)?.id
        let tab = BrowserTab(url: start)
        tabs = [tab]
        activeTabID = tab.id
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
        let key = sortKey
        let ascending = sortAscending
        isLoading = true

        let tabID = activeTabID
        loadTask = Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    try DirectoryLister.items(at: url, includeHidden: hidden)
                }.value
                guard !Task.isCancelled, let self, self.activeTabID == tabID else { return }
                // DirectoryLister already returns folders-first, name-ascending
                // order; sorting again on a 100k folder costs another second.
                let sorted = key == .name && ascending
                    ? listed
                    : FileSort.sorted(listed, by: key, ascending: ascending)
                self.items = sorted
                if let row = self.pendingScrollRow {
                    self.pendingScrollRow = nil
                    self.requestScroll(row)
                }
                if let pending = self.pendingSelection {
                    self.pendingSelection = nil
                    if self.items.contains(where: { $0.id == pending }) {
                        self.selection = [pending]
                    }
                }
                self.selection = self.selection.intersection(Set(self.visibleItems.map(\.id)))
                self.isLoading = false
                self.errorMessage = nil
                self.startWatching()
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.items = []
                self.isLoading = false
                self.errorMessage = error.localizedDescription
                self.watcher?.stop()
                self.watcher = nil
            }
        }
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
            self?.reload()
        }
        self.watcher = watcher
        watcher.start(url: currentURL)
    }
}
