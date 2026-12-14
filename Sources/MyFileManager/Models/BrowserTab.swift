import Foundation
import MyFileManagerKit

/// One tab keeps its own location, back/forward history, selection, search and
/// first visible row. The active tab's live values stay in `AppModel`; this is
/// the snapshot written back when the tab is deactivated.
struct BrowserTab: Identifiable {
    let id = UUID()
    var url: URL
    var history: [URL]
    var historyIndex = 0
    var selection: Set<URL> = []
    var searchText = ""
    var searchScope: SearchScope = .folder
    var selectedTag: String?
    var items: [FileItem] = []
    var scrollRow = 0

    init(url: URL) {
        self.url = url
        self.history = [url]
    }
}
