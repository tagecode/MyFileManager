import MyFileManagerKit
import SwiftUI

enum Appearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "System")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearanceRaw = Appearance.system.rawValue
    @AppStorage("lastTabAction") private var lastTabActionRaw = LastTabAction.newTab.rawValue
    @AppStorage("preview.showThumbnails") private var showThumbnails = true
    @AppStorage(PrivacyStore.Key.diagnosticsEnabled) private var diagnosticsEnabled = false
    @State private var fullDiskAccess = PrivacyAccess.fullDiskAccessStatus()
    @State private var recentLocationCount = 0
    @State private var searchHistoryCount = 0
    @State private var operationLogCount = 0
    @State private var showingPrivacyPolicy = false

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "dev"
        return "\(short) (\(build))"
    }

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
            privacyTab
                .tabItem {
                    Label("Privacy", systemImage: "lock.shield")
                }
            aboutTab
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .frame(width: 520, height: 410)
        .onAppear {
            refreshPrivacyCounts()
            fullDiskAccess = PrivacyAccess.fullDiskAccessStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            fullDiskAccess = PrivacyAccess.fullDiskAccessStatus()
        }
        .sheet(isPresented: $showingPrivacyPolicy) {
            PrivacyPolicyView()
        }
    }

    private var generalTab: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearanceRaw) {
                    ForEach(Appearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance.rawValue)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Browsing") {
                Picker("When closing the last tab", selection: $lastTabActionRaw) {
                    ForEach(LastTabAction.allCases) { action in
                        Text(action.title).tag(action.rawValue)
                    }
                }
                Toggle("Show Thumbnails", isOn: $showThumbnails)
                Text("Thumbnails are generated on demand and cached locally. Turn off to save memory in very large folders.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text("Switch hidden files, sorting, and the inspector from the toolbar.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var privacyTab: some View {
        Form {
            Section("Privacy & Security") {
                LabeledContent("Full Disk Access") {
                    HStack(spacing: 8) {
                        Text(fullDiskAccessText)
                            .foregroundStyle(fullDiskAccess == .granted ? .green : .secondary)
                        Button("Open Settings") {
                            PrivacyAccess.openFullDiskAccessSettings()
                        }
                    }
                }
                Toggle("Diagnostics", isOn: $diagnosticsEnabled)
                Text("Diagnostics are written only on this Mac and are never uploaded.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                LabeledContent("Recent Locations", value: "\(recentLocationCount)")
                Button("Clear Recent Locations") {
                    PrivacyStore().clearRecentLocations()
                    refreshPrivacyCounts()
                }
                .disabled(recentLocationCount == 0)
                LabeledContent("Search History", value: "\(searchHistoryCount)")
                Button("Clear Search History") {
                    PrivacyStore().clearSearchHistory()
                    refreshPrivacyCounts()
                }
                .disabled(searchHistoryCount == 0)
                LabeledContent("Operation Log", value: "\(operationLogCount)")
                Button("Clear Operation Log") {
                    PrivacyStore().clearOperationLog()
                    refreshPrivacyCounts()
                }
                .disabled(operationLogCount == 0)
                Button("Privacy Policy") { showingPrivacyPolicy = true }
                    .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        Form {
            Section("About") {
                LabeledContent("Version", value: version)
                LabeledContent("Project", value: String(localized: "MyFileManager"))
                Link("Project Home", destination: URL(string: "https://github.com/tagecode/MyFileManager")!)
                Text("MIT License")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var fullDiskAccessText: String {
        switch fullDiskAccess {
        case .granted: String(localized: "Granted")
        case .denied: String(localized: "Not Granted")
        case .unknown: String(localized: "Unknown")
        }
    }

    private func refreshPrivacyCounts() {
        let store = PrivacyStore()
        recentLocationCount = store.recentLocations.count
        searchHistoryCount = store.searchHistory.count
        operationLogCount = store.operationLog.count
    }
}
