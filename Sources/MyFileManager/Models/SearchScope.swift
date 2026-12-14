import Foundation

/// Where the search field looks. The default is the loaded folder snapshot;
/// subfolder search runs the background recursive scanner (SRCH-02).
enum SearchScope: String, CaseIterable, Identifiable, Sendable {
    case folder
    case subtrees

    var id: String { rawValue }

    var title: String {
        switch self {
        case .folder: String(localized: "Current Folder")
        case .subtrees: String(localized: "Folder and Subfolders")
        }
    }

    var compactTitle: String {
        switch self {
        case .folder: String(localized: "Current")
        case .subtrees: String(localized: "Subfolders")
        }
    }

    var symbol: String {
        switch self {
        case .folder: "folder"
        case .subtrees: "folder.badge.gearshape"
        }
    }

    var placeholder: String {
        switch self {
        case .folder: String(localized: "Search this folder")
        case .subtrees: String(localized: "Search folder and subfolders")
        }
    }
}
