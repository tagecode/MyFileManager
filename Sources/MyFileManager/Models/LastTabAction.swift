import Foundation

/// What ⌘W does when the window has a single tab.
enum LastTabAction: String, CaseIterable, Identifiable {
    case newTab
    case closeWindow

    var id: String { rawValue }

    var title: String {
        switch self {
        case .newTab: String(localized: "New Tab")
        case .closeWindow: String(localized: "Close Window")
        }
    }

    static var current: LastTabAction {
        let raw = UserDefaults.standard.string(forKey: "lastTabAction") ?? ""
        return LastTabAction(rawValue: raw) ?? .newTab
    }
}
