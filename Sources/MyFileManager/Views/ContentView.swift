import AppKit
import MyFileManagerKit
import SwiftUI

struct ContentView: View {
    @Bindable var workspace: WorkspaceModel
    @State private var showTransfers = false

    private var model: AppModel { workspace.activeModel }

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } content: {
            GeometryReader { geometry in
                let available = max(geometry.size.width - 1, 2)
                HStack(spacing: 0) {
                    pane(workspace.leftPane, side: .left)
                        .frame(width: workspace.showSecondPane ? available * workspace.splitFraction : geometry.size.width)
                    if workspace.showSecondPane {
                        paneDivider(available: available)
                        pane(workspace.rightPane, side: .right)
                    }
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
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    workspace.toggleSecondPane()
                } label: {
                    Label("Second Pane", systemImage: "rectangle.split.2x1")
                }
                .help("Show or hide the second pane")

                Button {
                    showTransfers = true
                } label: {
                    Label("Transfer Queue", systemImage: "arrow.left.arrow.right")
                }
                .help("Transfer Queue")
                .accessibilityIdentifier("transferQueueButton")

                Button {
                    model.showInspector.toggle()
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .help("Show or hide the inspector")
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let progress = model.mutation {
                MutationBar(progress: progress) {
                    model.cancelMutation()
                }
            }
        }
        .task {
            model.reload()
            let environment = ProcessInfo.processInfo.environment
            if let source = environment["APP_TRANSFER_DEMO_SRC"],
               let directory = environment["APP_TRANSFER_DEMO_DST"] {
                let count = Int(environment["APP_TRANSFER_DEMO_COUNT"] ?? "10") ?? 10
                await TransferCenter.shared.enqueue(
                    Array(repeating: URL(fileURLWithPath: source), count: count),
                    to: URL(fileURLWithPath: directory)
                )
            }
        }
        .sheet(isPresented: $showTransfers) {
            TransferQueueView(center: TransferCenter.shared)
        }
        .onReceive(NotificationCenter.default.publisher(for: .showTransferQueue)) { _ in
            showTransfers = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .pauseTransfers)) { _ in
            TransferCenter.shared.pause()
        }
        .onReceive(NotificationCenter.default.publisher(for: .resumeTransfers)) { _ in
            TransferCenter.shared.resume()
        }
        .onReceive(NotificationCenter.default.publisher(for: .transferQueueFinished)) { _ in
            workspace.leftPane.reload()
            workspace.rightPane.reload()
        }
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

    private func paneDivider(available: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(width: 1)
            Rectangle()
                .fill(Color.black.opacity(0.001))
                .frame(width: 12)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            let fraction = (available * workspace.splitFraction + value.translation.width) / available
                            workspace.splitFraction = min(max(fraction, 0.25), 0.75)
                        }
                )
        }
        .frame(width: 9)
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
            PaneToolbarView(model: model, onActivate: onActivate)
            PathBarView(model: model)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 30)
                .background(.bar)
                .overlay(alignment: .bottom) { Divider() }
                .simultaneousGesture(TapGesture().onEnded { onActivate() })
            FileListPane(model: model, onActivate: onActivate, onSwitchPane: onSwitchPane)
            BrowserStatusBar(model: model)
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

private struct BrowserStatusBar: View {
    @Bindable var model: AppModel

    var body: some View {
        let shown = model.visibleItems
        let selected = model.selectedItems
        HStack(spacing: 12) {
            if model.isRecursiveSearchActive {
                if model.isRecursiveSearching {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(verbatim: L10n.items(shown.count))
                if model.recursiveScanned > 0 {
                    Text(verbatim: String(
                        format: String(localized: "Scanned %lld · %.1fs"),
                        Int64(model.recursiveScanned),
                        model.recursiveElapsed
                    ))
                }
                if model.recursiveTruncated {
                    Text("Results truncated")
                }
                if let error = model.recursiveError {
                    Text(error)
                        .foregroundStyle(.red)
                        .lineLimit(1)
                }
                if model.isRecursiveSearching {
                    Button("Cancel") { model.cancelRecursiveSearch() }
                        .buttonStyle(.borderless)
                }
            } else if model.isSearching {
                Text(verbatim: String(
                    format: String(localized: "Filtered %lld of %lld"),
                    shown.count,
                    model.items.count
                ))
            } else {
                Text(verbatim: model.items.isEmpty ? "" : L10n.items(model.items.count))
            }

            Spacer(minLength: 8)

            if !selected.isEmpty {
                Text(verbatim: String(
                    format: String(localized: "%lld selected"),
                    selected.count
                ))
                let total = selected.compactMap(\.size).reduce(0, +)
                if total > 0 {
                    Text(verbatim: ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .frame(height: 26)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct PaneToolbarView: View {
    @Bindable var model: AppModel
    let onActivate: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button { model.goBack(); onActivate() } label: {
                Image(systemName: "chevron.left")
            }
            .disabled(!model.canGoBack)
            .help("Back")

            Button { model.goForward(); onActivate() } label: {
                Image(systemName: "chevron.right")
            }
            .disabled(!model.canGoForward)
            .help("Forward")

            Button { model.goUp(); onActivate() } label: {
                Image(systemName: "chevron.up")
            }
            .disabled(model.currentURL.path == "/")
            .help("Enclosing Folder")

            Divider().frame(height: 16)

            SearchField(
                text: Binding(get: { model.searchText }, set: { model.searchText = $0 }),
                placeholder: model.searchScope.placeholder,
                focusToken: model.focusSearchToken
            )
            .frame(width: 150)

            Menu {
                Picker(
                    "Search Scope",
                    selection: Binding(get: { model.searchScope }, set: { model.searchScope = $0 })
                ) {
                    ForEach(SearchScope.allCases) { scope in
                        Label(scope.title, systemImage: scope.symbol)
                            .tag(scope)
                    }
                }
            } label: {
                Label(model.searchScope.compactTitle, systemImage: model.searchScope.symbol)
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Search Scope")

            Spacer(minLength: 4)

            Menu {
                Picker("Sort By", selection: Binding(get: { model.sortKey }, set: { model.sortKey = $0 })) {
                    Text("Name").tag(FileSortKey.name)
                    Text("Date Modified").tag(FileSortKey.modified)
                    Text("Size").tag(FileSortKey.size)
                }
                Toggle("Ascending", isOn: Binding(get: { model.sortAscending }, set: { model.sortAscending = $0 }))
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sort")

            Button { model.toggleHidden() } label: {
                Image(systemName: model.includeHidden ? "eye.slash" : "eye")
            }
            .help("Show or hide hidden files")

            Button { model.reload() } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Refresh")
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .simultaneousGesture(TapGesture().onEnded { onActivate() })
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
