import Foundation

/// Sidebar bookmarks are just folder paths in UserDefaults. Keeping the store
/// free of AppKit makes it easy to test and to migrate later.
enum BookmarkStore {
    private static let key = "sidebar.bookmarks"
    private static let namesKey = "sidebar.bookmarkNames"

    static func load() -> [SidebarLocation] {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        let names = UserDefaults.standard.dictionary(forKey: namesKey) as? [String: String] ?? [:]
        return paths.compactMap { path in
            let url = URL(fileURLWithPath: path).standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { return nil }
            return SidebarLocation(
                id: url,
                name: names[path] ?? (url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent),
                symbol: "bookmark",
                isBookmark: true
            )
        }
    }

    static func save(_ bookmarks: [SidebarLocation]) {
        let defaults = UserDefaults.standard
        defaults.set(bookmarks.map { $0.id.path }, forKey: key)
        var names: [String: String] = [:]
        for bookmark in bookmarks {
            let fallback = bookmark.id.lastPathComponent.isEmpty ? bookmark.id.path : bookmark.id.lastPathComponent
            if bookmark.name != fallback { names[bookmark.id.path] = bookmark.name }
        }
        defaults.set(names, forKey: namesKey)
        defaults.synchronize()
    }
}
