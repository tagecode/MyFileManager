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
                ContentUnavailableView(
                    "\(model.selectedItems.count) 个项目",
                    systemImage: "square.stack",
                    description: Text("多选时不显示聚合详情")
                )
            } else {
                ContentUnavailableView(
                    "未选择项目",
                    systemImage: "sidebar.right",
                    description: Text("选择文件或文件夹查看详情")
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
            infoRow("种类", kind(for: item))
            infoRow("大小", size(for: item))
            infoRow("修改时间", item.modified?.formatted(date: .abbreviated, time: .shortened) ?? "—")
            infoRow("创建时间", item.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "—")
            if item.isUbiquitous {
                infoRow("iCloud", cloud(for: item))
            }
            Divider().gridCellColumns(2)
            infoRow("路径", item.url.path)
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
        if item.isSymbolicLink { return "符号链接" }
        if item.isPackage { return "包" }
        if item.isDirectory { return "文件夹" }
        let ext = item.url.pathExtension
        return ext.isEmpty ? "文件" : "\(ext.uppercased()) 文件"
    }

    private func size(for item: FileItem) -> String {
        if item.isDirectory { return "—" }
        guard let size = item.size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    private func cloud(for item: FileItem) -> String {
        switch item.cloudStatus {
        case .local: return "已下载"
        case .notDownloaded: return "仅云端"
        case .downloading: return "正在下载"
        case .unknown: return "未知"
        }
    }
}
