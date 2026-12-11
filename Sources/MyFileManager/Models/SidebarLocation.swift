import Foundation

struct SidebarLocation: Identifiable, Hashable {
    let id: URL
    let name: String
    let symbol: String

    static func match(_ url: URL) -> SidebarLocation? {
        all.first { $0.id.standardizedFileURL.path == url.standardizedFileURL.path }
    }

    static var all: [SidebarLocation] { favorites + volumes }

    static var favorites: [SidebarLocation] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var result: [SidebarLocation] = [
            SidebarLocation(id: home, name: "主目录", symbol: "house")
        ]
        let entries: [(String, String, String)] = [
            ("桌面", "desktopcomputer", "Desktop"),
            ("文稿", "doc.text", "Documents"),
            ("下载", "arrow.down.circle", "Downloads"),
            ("影片", "film", "Movies"),
            ("音乐", "music.note", "Music"),
            ("图片", "photo", "Pictures"),
        ]
        for (name, symbol, path) in entries {
            let url = home.appending(path: path)
            if FileManager.default.fileExists(atPath: url.path) {
                result.append(SidebarLocation(id: url, name: name, symbol: symbol))
            }
        }
        return result
    }

    static var volumes: [SidebarLocation] {
        var result = [
            SidebarLocation(id: URL(fileURLWithPath: "/"), name: "Macintosh HD", symbol: "internaldrive")
        ]
        let icloud = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: icloud.path) {
            result.append(SidebarLocation(id: icloud, name: "iCloud Drive", symbol: "icloud"))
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
            result.append(SidebarLocation(id: url, name: name, symbol: "externaldrive"))
        }
        return result
    }
}
