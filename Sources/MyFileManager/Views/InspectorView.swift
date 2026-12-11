import AppKit
import MyFileManagerKit
import SwiftUI

struct InspectorView: View {
    @Bindable var model: AppModel

    var body: some View {
        Group {
            if model.selectedItems.count == 1, let item = model.selectedItems.first {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        header(for: item)
                        Divider()
                        info(for: item)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if model.selectedItems.count > 1 {
                ContentUnavailableView {
                    Label {
                        Text(verbatim: L10n.items(model.selectedItems.count))
                    } icon: {
                        Image(systemName: "square.stack")
                    }
                } description: {
                    Text("Details are unavailable for multiple selection.")
                }
            } else {
                ContentUnavailableView(
                    "No Selection",
                    systemImage: "sidebar.right",
                    description: Text("Select a file or folder to see its details.")
                )
            }
        }
        .background(.background)
    }

    private func header(for item: FileItem) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .frame(width: 64, height: 64)
            Text(item.name)
                .font(.title3)
                .lineLimit(2)
                .textSelection(.enabled)
        }
    }

    private func info(for item: FileItem) -> some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 9) {
            infoRow(String(localized: "Kind"), kind(for: item))
            infoRow(String(localized: "Size"), size(for: item))
            infoRow(String(localized: "Date Modified"), item.modified?.formatted(date: .abbreviated, time: .shortened) ?? "—")
            infoRow(String(localized: "Date Created"), item.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "—")
            if item.isUbiquitous {
                infoRow("iCloud", cloud(for: item))
            }
            Divider().gridCellColumns(2)
            infoRow(String(localized: "Path"), item.url.path)
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
                .lineLimit(3)
        }
    }

    private func kind(for item: FileItem) -> String {
        if item.isSymbolicLink { return String(localized: "Symbolic Link") }
        if item.isPackage { return String(localized: "Package") }
        if item.isDirectory { return String(localized: "Folder") }
        let ext = item.url.pathExtension
        return ext.isEmpty ? String(localized: "File") : String(localized: "\(ext.uppercased()) File")
    }

    private func size(for item: FileItem) -> String {
        if item.isDirectory { return "—" }
        guard let size = item.size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private func cloud(for item: FileItem) -> String {
        switch item.cloudStatus {
        case .local: return String(localized: "Downloaded")
        case .notDownloaded: return String(localized: "In the Cloud")
        case .downloading: return String(localized: "Downloading")
        case .unknown: return String(localized: "Unknown")
        }
    }
}
