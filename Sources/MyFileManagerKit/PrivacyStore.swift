import Foundation

/// Local, clearable privacy data. Everything lives in UserDefaults; nothing is
/// uploaded and no file contents are stored.
public struct PrivacyStore: @unchecked Sendable {
    public enum Key {
        public static let diagnosticsEnabled = "privacy.diagnosticsEnabled"
        public static let recentLocations = "privacy.recentLocations"
        public static let searchHistory = "privacy.searchHistory"
        public static let operationLog = "privacy.operationLog"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var isDiagnosticsEnabled: Bool {
        get { defaults.bool(forKey: Key.diagnosticsEnabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.diagnosticsEnabled) }
    }

    public var recentLocations: [String] {
        defaults.stringArray(forKey: Key.recentLocations) ?? []
    }

    public var searchHistory: [String] {
        defaults.stringArray(forKey: Key.searchHistory) ?? []
    }

    public var operationLog: [String] {
        defaults.stringArray(forKey: Key.operationLog) ?? []
    }

    public func recordLocation(_ path: String, limit: Int = 30) {
        guard !path.isEmpty else { return }
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        var items = recentLocations
        items.removeAll { URL(fileURLWithPath: $0).standardizedFileURL.path == normalized }
        items.insert(normalized, at: 0)
        if items.count > limit { items = Array(items.prefix(limit)) }
        defaults.set(items, forKey: Key.recentLocations)
    }

    public func recordSearch(_ query: String, limit: Int = 20) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var items = searchHistory
        items.removeAll { $0.compare(trimmed, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }
        items.insert(trimmed, at: 0)
        if items.count > limit { items = Array(items.prefix(limit)) }
        defaults.set(items, forKey: Key.searchHistory)
    }

    public func recordOperation(_ entry: String, limit: Int = 1_000) {
        let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var items = operationLog
        items.append(trimmed)
        if items.count > limit { items = Array(items.suffix(limit)) }
        defaults.set(items, forKey: Key.operationLog)
    }

    public func clearRecentLocations() {
        defaults.removeObject(forKey: Key.recentLocations)
    }

    public func clearSearchHistory() {
        defaults.removeObject(forKey: Key.searchHistory)
    }

    public func clearOperationLog() {
        defaults.removeObject(forKey: Key.operationLog)
    }
}
