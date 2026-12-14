import SwiftUI

struct FileListPane: View {
    @Bindable var model: AppModel
    var onActivate: () -> Void = {}
    var onSwitchPane: () -> Void = {}

    var body: some View {
        let shown = model.visibleItems
        ZStack {
            FileTableView(
                items: shown,
                selection: $model.selection,
                renameToken: model.renameRequestToken,
                scrollRequestRow: model.scrollRequestRow,
                scrollRequestToken: model.scrollRequestToken,
                onScroll: { model.markScroll($0) },
                onOpen: { item in model.open(item) },
                onRename: { item, name in model.rename(item, to: name) },
                onRenameUnavailable: { model.showBatchRenameNotice() },
                onDrop: { urls, target, move in
                    model.importItems(urls, into: target?.url ?? model.currentURL, move: move)
                },
                hiddenColumns: model.hiddenColumns,
                onActivate: onActivate,
                onSwitchPane: onSwitchPane,
                folderSizes: model.folderSizes,
                onRequestFolderSize: { model.requestFolderSize(for: $0) }
            )
            .opacity(model.isLoading && shown.isEmpty ? 0 : 1)

            if model.isLoading && shown.isEmpty {
                ProgressView("Reading…")
            } else if shown.isEmpty && !model.isLoading {
                if model.isSearching {
                    ContentUnavailableView {
                        Label("No Matches", systemImage: "magnifyingglass")
                    } description: {
                        Text(verbatim: String(localized: "No items named “\(model.effectiveSearchText)”"))
                    } actions: {
                        Button("Clear Search") { model.clearSearch() }
                    }
                } else {
                    ContentUnavailableView(
                        "Empty Folder",
                        systemImage: "folder",
                        description: Text("Nothing to show here.")
                    )
                }
            }
        }
        .navigationTitle(model.currentFolderName)
        .navigationSubtitle(subtitle(itemCount: shown.count))
    }

    private func subtitle(itemCount: Int) -> String {
        if model.isSearching {
            return "\(itemCount) / \(L10n.items(model.items.count))"
        }
        return model.items.isEmpty ? "" : L10n.items(itemCount)
    }
}
