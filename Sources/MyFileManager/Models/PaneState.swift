import Foundation
import MyFileManagerKit
import Observation

/// Everything that belongs to one browsing pane. A window owns one or two
/// of these; commands always act on the focused pane.
@MainActor
@Observable
final class PaneState {
    var currentURL: URL
    var tabs: [BrowserTab]
    var activeTabID: UUID
    var items: [FileItem] = []
    var selection: Set<URL> = []
    var isLoading = false
    var errorMessage: String?
    var sidebarSelection: URL?
    var history: [URL]
    var historyIndex: Int
    var searchText = ""
    var filteredSearchText = ""
    var searchScope: SearchScope = .folder
    var recursiveItems: [FileItem] = []
    var recursiveScanned = 0
    var recursiveElapsed: TimeInterval = 0
    var recursiveTruncated = false
    var recursiveError: String?
    var isRecursiveSearching = false
    var selectedTag: String?
    @ObservationIgnored var searchReturnScrollRow: Int?
    @ObservationIgnored var currentScrollRow = 0
    @ObservationIgnored var pendingScrollRow: Int?

    init(url: URL) {
        currentURL = url
        history = [url]
        historyIndex = 0
        sidebarSelection = SidebarLocation.match(url)?.id
        let tab = BrowserTab(url: url)
        tabs = [tab]
        activeTabID = tab.id
    }
}
