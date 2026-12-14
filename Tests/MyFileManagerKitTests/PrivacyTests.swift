import Foundation
import Testing
@testable import MyFileManagerKit

struct PrivacyTests {
    private func makeStore() -> (PrivacyStore, UserDefaults) {
        let suite = "mfm.privacy.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return (PrivacyStore(defaults: defaults), defaults)
    }

    @Test func recentLocationsAreDeduplicatedAndLimited() {
        let (store, _) = makeStore()
        for index in 0..<35 {
            store.recordLocation("/tmp/folder-\(index)", limit: 30)
        }
        store.recordLocation("/tmp/folder-34", limit: 30)
        #expect(store.recentLocations.count == 30)
        #expect(store.recentLocations.first == "/tmp/folder-34")
        #expect(store.recentLocations.filter { $0.hasSuffix("folder-34") }.count == 1)
    }

    @Test func searchHistoryDeduplicatesCaseInsensitively() {
        let (store, _) = makeStore()
        store.recordSearch("Report")
        store.recordSearch("report")
        #expect(store.searchHistory == ["report"])
    }

    @Test func clearingKeysRemovesOnlyTheirData() {
        let (store, defaults) = makeStore()
        store.isDiagnosticsEnabled = true
        store.recordLocation("/tmp/a")
        store.recordSearch("alpha")
        store.recordOperation("Rename a → b")
        store.clearRecentLocations()
        store.clearSearchHistory()
        store.clearOperationLog()
        #expect(store.recentLocations.isEmpty)
        #expect(store.searchHistory.isEmpty)
        #expect(store.operationLog.isEmpty)
        #expect(defaults.bool(forKey: PrivacyStore.Key.diagnosticsEnabled))
    }

    @Test func operationLogIsCapped() {
        let (store, _) = makeStore()
        for index in 0..<1_005 { store.recordOperation("op \(index)") }
        #expect(store.operationLog.count == 1_000)
        #expect(store.operationLog.last == "op 1004")
    }
}
