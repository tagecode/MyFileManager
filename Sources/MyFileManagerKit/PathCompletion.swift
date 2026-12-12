import Foundation

/// Tab completion for the path bar. Only folders are suggested: the path bar
/// navigates folders, and a file suggestion would always fail on Return.
public enum PathCompletion {
    public static func suggestions(for input: String, limit: Int = 30) -> [String] {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let expanded = (trimmed as NSString).expandingTildeInPath
        let folder: String
        let prefix: String
        if trimmed.hasSuffix("/") {
            folder = expanded
            prefix = ""
        } else {
            folder = (expanded as NSString).deletingLastPathComponent
            prefix = (expanded as NSString).lastPathComponent
        }
        let base = folder.isEmpty ? "/" : folder
        let baseURL = URL(fileURLWithPath: base, isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: baseURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: []
        ) else { return [] }

        let matches = urls.compactMap { url -> String? in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey])
            guard values?.isDirectory == true else { return nil }
            guard prefix.isEmpty || url.lastPathComponent.hasPrefix(prefix) else { return nil }
            return url.path + "/"
        }
        return Array(matches.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.prefix(limit))
    }
}
