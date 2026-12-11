import SwiftUI

struct FileListPane: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack {
            FileTableView(
                items: model.items,
                selection: $model.selection,
                onOpen: { item in model.open(item) }
            )
            .opacity(model.isLoading && model.items.isEmpty ? 0 : 1)

            if model.isLoading && model.items.isEmpty {
                ProgressView("正在读取…")
            } else if model.items.isEmpty && !model.isLoading {
                ContentUnavailableView(
                    "空文件夹",
                    systemImage: "folder",
                    description: Text("这里没有可显示的项目")
                )
            }
        }
        .navigationTitle(model.currentFolderName)
        .navigationSubtitle(model.items.isEmpty ? "" : "\(model.items.count) 项")
    }
}
