import AppKit
import Foundation

enum FullDiskAccessStatus {
    case granted
    case denied
    case unknown
}

/// Checks Full Disk Access without asking the user to pick a file. The TCC
/// database is unreadable without the privilege, so it is a reliable local
/// probe; if none of the known probes exist the state cannot be determined.
enum PrivacyAccess {
    static let settingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
    )!

    private static var probePaths: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "\(home)/Library/Application Support/com.apple.TCC/TCC.db",
            "/Library/Application Support/com.apple.TCC/TCC.db",
        ]
    }

    static func fullDiskAccessStatus() -> FullDiskAccessStatus {
        for path in probePaths {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { continue }
            do {
                if isDirectory.boolValue {
                    _ = try FileManager.default.contentsOfDirectory(atPath: path)
                } else {
                    _ = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
                }
                return .granted
            } catch {
                let nsError = error as NSError
                if nsError.domain == NSPOSIXErrorDomain,
                   nsError.code == Int(EACCES) || nsError.code == Int(EPERM) {
                    return .denied
                }
                return .denied
            }
        }
        return .unknown
    }

    static func openFullDiskAccessSettings() {
        NSWorkspace.shared.open(settingsURL)
    }
}
