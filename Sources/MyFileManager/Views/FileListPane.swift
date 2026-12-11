import SwiftUI

struct FileListPane: View {
    @Bindable var model: AppModel

    var body: some View {
        let shown = model.visibleItems
        ZStack {
            FileTableView(
                items: shown,
                selection: $model.selection,
                onOpen: { item in model.open(item) }
            )
            .opacity(model.isLoading && shown.isEmpty ? 0 : 1)

            if model.isLoading && shown.isEmpty {
                ProgressView("正在读取…")
            } else if shown.isEmpty && !model.isLoading {
                if model.isSearching {
                    ContentUnavailableView {
                        Label("没有匹配项", systemImage: "magnifyingglass")
                    } description: {
                        Text("没有名称包含“\(model.searchText)”的项目")
                    } actions: {
                        Button("清除搜索") { model.clearSearch() }
                    }
                } else {
                    ContentUnavailableView(
                        "空文件夹",
                        systemImage: "folder",
                        description: Text("这里没有可显示的项目")
                    )
                }
            }
        }
        .navigationTitle(model.currentFolderName)
        .navigationSubtitle(subtitle(itemCount: shown.count))
    }

    private func subtitle(itemCount: Int) -> String {
        if model.isSearching {
            return "\(itemCount) / \(model.items.count) 项"
        }
        return model.items.isEmpty ? "" : "\(itemCount) 项"
    }
}
