import Foundation

struct SidebarLocation: Identifiable, Hashable {
    let id: URL
    let name: String
    let symbol: String
    /// Trailing detail such as free space on a volume.
    let detail: String?
    let isBookmark: Bool

    init(id: URL, name: String, symbol: String, detail: String? = nil, isBookmark: Bool = false) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.detail = detail
        self.isBookmark = isBookmark
    }

    static func match(_ url: URL) -> SidebarLocation? {
        all.first { $0.id.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    static var all: [SidebarLocation] { favorites + volumes }

    static var favorites: [SidebarLocation] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var result: [SidebarLocation] = [
            SidebarLocation(id: home, name: String(localized: "Home"), symbol: "house")
        ]
        let entries: [(String, String, String)] = [
            ("Desktop", "desktopcomputer", "Desktop"),
            ("Documents", "doc.text", "Documents"),
            ("Downloads", "arrow.down.circle", "Downloads"),
            ("Movies", "film", "Movies"),
            ("Music", "music.note", "Music"),
            ("Pictures", "photo", "Pictures"),
        ]
        for (name, symbol, path) in entries {
            let url = home.appending(path: path)
            if FileManager.default.fileExists(atPath: url.path) {
                result.append(SidebarLocation(id: url, name: NSLocalizedString(name, comment: ""), symbol: symbol))
            }
        }
        return result
    }

    static var volumes: [SidebarLocation] {
        var result = [
            SidebarLocation(
                id: URL(fileURLWithPath: "/"),
                name: String(localized: "Macintosh HD"),
                symbol: "internaldrive",
                detail: capacityDetail(for: URL(fileURLWithPath: "/"))
            )
        ]
        let icloud = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: icloud.path) {
            result.append(SidebarLocation(id: icloud, name: String(localized: "iCloud Drive"), symbol: "icloud"))
        }
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsLocalKey]
        for url in FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) ?? [] {
            guard url.path != "/" else { continue }
            let values = try? url.resourceValues(forKeys: [.volumeIsLocalKey])
            guard values?.volumeIsLocal == true else { continue }
            let name = (try? url.resourceValues(forKeys: [.volumeNameKey]))?.volumeName ?? url.lastPathComponent
            result.append(
                SidebarLocation(
                    id: url,
                    name: name,
                    symbol: "externaldrive",
                    detail: capacityDetail(for: url)
                )
            )
        }
        return result
    }

    private static func capacityDetail(for url: URL) -> String? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? url.resourceValues(forKeys: keys),
              let bytes = values.volumeAvailableCapacityForImportantUsage else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
