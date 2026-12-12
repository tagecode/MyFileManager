import AppKit
import Foundation
import MyFileManagerKit
import Observation

@MainActor
@Observable
final class AppModel {
    var currentURL: URL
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
        }
    }

    private(set) var focusSearchToken = 0

    /// Incremented by the File menu; the table starts inline editing when it
    /// changes, so the menu and the Return key share one code path.
    var renameRequestToken = 0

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

    init() {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let start = ProcessInfo.processInfo.environment["APP_START_PATH"]
            .map { URL(fileURLWithPath: $0).standardizedFileURL } ?? home
        currentURL = start
        history = [start]
        historyIndex = 0
        sidebarSelection = SidebarLocation.match(start)?.id
    }

    var currentFolderName: String {
        currentURL.path == "/" ? String(localized: "Macintosh HD") : currentURL.lastPathComponent
    }

    var canGoBack: Bool { historyIndex > 0 }
    var canGoForward: Bool { historyIndex < history.count - 1 }
    var selectedItems: [FileItem] { items.filter { selection.contains($0.id) } }

    func reload() {
        loadTask?.cancel()
        let url = currentURL
        let hidden = includeHidden
        let key = sortKey
        let ascending = sortAscending
        isLoading = true

        loadTask = Task { [weak self] in
            do {
                let listed = try await Task.detached(priority: .userInitiated) {
                    try DirectoryLister.items(at: url, includeHidden: hidden)
                }.value
                guard !Task.isCancelled, let self else { return }
                // DirectoryLister already returns folders-first, name-ascending
                // order; sorting again on a 100k folder costs another second.
                let sorted = key == .name && ascending
                    ? listed
                    : FileSort.sorted(listed, by: key, ascending: ascending)
                self.items = sorted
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

    func go(to url: URL) {
        let target = url.standardizedFileURL
        guard target != currentURL else {
            reload()
            return
        }
        currentURL = target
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
