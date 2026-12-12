import AppKit
import MyFileManagerKit
import SwiftUI

struct ContentView: View {
    @Bindable var workspace: WorkspaceModel

    private var model: AppModel { workspace.activeModel }

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } content: {
            HStack(spacing: 0) {
                pane(workspace.leftPane, side: .left)
                    .frame(minWidth: 340)
                if workspace.showSecondPane {
                    Divider()
                    pane(workspace.rightPane, side: .right)
                        .frame(minWidth: 340)
                }
            }
            .navigationSplitViewColumnWidth(min: 680, ideal: 980)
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
                    text: Binding(get: { model.searchText }, set: { model.searchText = $0 }),
                    placeholder: String(localized: "Search this folder"),
                    focusToken: model.focusSearchToken
                )
                .frame(width: 210)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("Sort By", selection: Binding(get: { model.sortKey }, set: { model.sortKey = $0 })) {
                        Text("Name").tag(FileSortKey.name)
                        Text("Date Modified").tag(FileSortKey.modified)
                        Text("Size").tag(FileSortKey.size)
                    }
                    Toggle("Ascending", isOn: Binding(get: { model.sortAscending }, set: { model.sortAscending = $0 }))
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
                    workspace.toggleSecondPane()
                } label: {
                    Label("Second Pane", systemImage: "rectangle.split.2x1")
                }
                .help("Show or hide the second pane")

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

    private func pane(_ pane: AppModel, side: WorkspaceModel.Side) -> some View {
        BrowserColumn(
            model: pane,
            isActive: workspace.activeSide == side,
            onActivate: { workspace.activate(side) },
            onSwitchPane: { workspace.switchPane() }
        )
    }
}

private struct BrowserColumn: View {
    @Bindable var model: AppModel
    let isActive: Bool
    let onActivate: () -> Void
    let onSwitchPane: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            TabBarView(model: model)
                .simultaneousGesture(TapGesture().onEnded { onActivate() })
            PathBarView(model: model)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 30)
                .background(.bar)
                .overlay(alignment: .bottom) { Divider() }
                .simultaneousGesture(TapGesture().onEnded { onActivate() })
            FileListPane(model: model, onActivate: onActivate, onSwitchPane: onSwitchPane)
        }
        .task { model.reload() }
        .onChange(of: model.selection) { _, _ in onActivate() }
        .onChange(of: model.currentURL) { _, _ in onActivate() }
        .overlay {
            Rectangle()
                .strokeBorder(isActive ? Color.accentColor : .clear, lineWidth: 2)
                .allowsHitTesting(false)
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
