import AppKit
import MyFileManagerKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } content: {
            VStack(spacing: 0) {
                TabBarView(model: model)
                PathBarView(model: model)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 30)
                    .background(.bar)
                    .overlay(alignment: .bottom) { Divider() }
                FileListPane(model: model)
            }
            .navigationSplitViewColumnWidth(min: 460, ideal: 680)
        } detail: {
            if model.showInspector {
                InspectorView(model: model)
                    .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: 400)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshPasteboardState()
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    model.goBack()
                } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .disabled(!model.canGoBack)
                .help("Back to the previous folder")

                Button {
                    model.goForward()
                } label: {
                    Label("Forward", systemImage: "chevron.right")
                }
                .disabled(!model.canGoForward)
                .help("Forward to the next folder")

                Button {
                    model.goUp()
                } label: {
                    Label("Enclosing Folder", systemImage: "chevron.up")
                }
                .disabled(model.currentURL.path == "/")
                .help("Go to the enclosing folder")
            }

            ToolbarItem(placement: .primaryAction) {
                SearchField(
                    text: $model.searchText,
                    placeholder: String(localized: "Search this folder"),
                    focusToken: model.focusSearchToken
                )
                .frame(width: 210)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Sort By", selection: $model.sortKey) {
                        Text("Name").tag(FileSortKey.name)
                        Text("Date Modified").tag(FileSortKey.modified)
                        Text("Size").tag(FileSortKey.size)
                    }
                    Toggle("Ascending", isOn: $model.sortAscending)
                } label: {
                    Label("Sort", systemImage: "arrow.up.arrow.down")
                }
                .help("Sort")

                Button {
                    model.toggleHidden()
                } label: {
                    Label(
                        model.includeHidden ? String(localized: "Hide Hidden Files") : String(localized: "Show Hidden Files"),
                        systemImage: model.includeHidden ? "eye.slash" : "eye"
                    )
                }
                .help("Show or hide hidden files")

                Button {
                    model.showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Show or hide the inspector")

                Button {
                    model.reload()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let progress = model.mutation {
                MutationBar(progress: progress) {
                    model.cancelMutation()
                }
            }
        }
        .task { model.reload() }
        .onChange(of: model.sidebarSelection) { _, newValue in
            guard let url = newValue, url.standardizedFileURL != model.currentURL else { return }
            model.go(to: url)
        }
        .alert(
            "Can’t Open Folder",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct MutationBar: View {
    let progress: MutationProgress
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView(
                value: Double(progress.completed),
                total: Double(max(progress.total, 1))
            )
            .frame(width: 160)
            Text(verbatim: "\(progress.title) \(progress.completed) / \(progress.total)")
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", action: cancel)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
