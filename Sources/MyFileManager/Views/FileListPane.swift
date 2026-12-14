import SwiftUI

struct FileListPane: View {
    @Bindable var model: AppModel
    var onActivate: () -> Void = {}
    var onSwitchPane: () -> Void = {}
    @AppStorage("preview.showThumbnails") private var showsThumbnails = true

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
                showsThumbnails: showsThumbnails,
                searchRootURL: model.isRecursiveSearchActive ? model.currentURL : nil,
                onActivate: onActivate,
                onSwitchPane: onSwitchPane,
                folderSizes: model.folderSizes,
                onRequestFolderSize: { model.requestFolderSize(for: $0) }
            )
            .opacity(model.isLoading && shown.isEmpty ? 0 : 1)

            if model.isLoading && shown.isEmpty {
                ProgressView("Reading…")
            } else if shown.isEmpty && !model.isLoading {
                if model.isRecursiveSearchActive && model.isRecursiveSearching {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Searching…")
                            .font(.headline)
                        Text(verbatim: String(
                            format: String(localized: "Scanned %lld items"),
                            Int64(model.recursiveScanned)
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                } else if model.isRecursiveSearchActive, let error = model.recursiveError {
                    ContentUnavailableView {
                        Label("Search Failed", systemImage: "exclamationmark.triangle")
                    } description: {
                        Text(error)
                    }
                } else if model.isSearching {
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
            if model.isRecursiveSearchActive {
                return L10n.items(itemCount)
            }
            return "\(itemCount) / \(L10n.items(model.items.count))"
        }
        return model.items.isEmpty ? "" : L10n.items(itemCount)
    }
}
