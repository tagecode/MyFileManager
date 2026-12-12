import Foundation

/// Sidebar bookmarks are just folder paths in UserDefaults. Keeping the store
/// free of AppKit makes it easy to test and to migrate later.
enum BookmarkStore {
    private static let key = "sidebar.bookmarks"

    static func load() -> [SidebarLocation] {
        let paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        return paths.compactMap { path in
            let url = URL(fileURLWithPath: path).standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { return nil }
            return SidebarLocation(
                id: url,
                name: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent,
                symbol: "bookmark",
                isBookmark: true
            )
        }
    }

    static func save(_ bookmarks: [SidebarLocation]) {
        UserDefaults.standard.set(bookmarks.map { $0.id.path }, forKey: key)
    }
}
