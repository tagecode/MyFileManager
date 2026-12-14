import SwiftUI

/// Local, offline privacy statement. The full text lives in docs/PRIVACY.md;
/// this sheet keeps the essentials reachable without opening a browser.
struct PrivacyPolicyView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Privacy Policy")
                .font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("This app has no accounts, telemetry, ads, or network request code. File names, paths, search terms, thumbnails, and file contents never leave this Mac.")
                    Text("Local data: up to 30 recent locations, 20 search terms, and an optional diagnostics log (off by default) of successful file operations. Thumbnails are generated on demand and cached locally.")
                    Text("You can clear recent locations, search history, and the operation log in Settings. Turning off Show Thumbnails stops new thumbnail generation.")
                    Text("Full Disk Access is optional and can only be granted by you in System Settings. The app never requests it automatically.")
                    Text("The complete policy is in docs/PRIVACY.md in the project repository.")
                }
                .font(.body)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("OK") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520, height: 420)
    }
}
