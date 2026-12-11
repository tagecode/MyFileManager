import MyFileManagerKit
import SwiftUI

struct ContentView: View {
    @Bindable var model: AppModel

    var body: some View {
        NavigationSplitView {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 300)
        } content: {
            FileListPane(model: model)
                .navigationSplitViewColumnWidth(min: 460, ideal: 680)
        } detail: {
            if model.showInspector {
                InspectorView(model: model)
                    .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: 400)
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    model.goBack()
                } label: {
                    Label("返回", systemImage: "chevron.left")
                }
                .disabled(!model.canGoBack)
                .help("返回上一页")

                Button {
                    model.goForward()
                } label: {
                    Label("前进", systemImage: "chevron.right")
                }
                .disabled(!model.canGoForward)
                .help("前进到下一页")

                Button {
                    model.goUp()
                } label: {
                    Label("上层文件夹", systemImage: "chevron.up")
                }
                .disabled(model.currentURL.path == "/")
                .help("前往上层文件夹")
            }

            ToolbarItem(placement: .primaryAction) {
                SearchField(
                    text: $model.searchText,
                    placeholder: "搜索当前文件夹",
                    focusToken: model.focusSearchToken
                )
                .frame(width: 210)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Picker("排序依据", selection: $model.sortKey) {
                        Text("名称").tag(FileSortKey.name)
                        Text("修改日期").tag(FileSortKey.modified)
                        Text("大小").tag(FileSortKey.size)
                    }
                    Toggle("升序", isOn: $model.sortAscending)
                } label: {
                    Label("排序", systemImage: "arrow.up.arrow.down")
                }
                .help("排序")

                Button {
                    model.toggleHidden()
                } label: {
                    Label(
                        model.includeHidden ? "不显示隐藏文件" : "显示隐藏文件",
                        systemImage: model.includeHidden ? "eye.slash" : "eye"
                    )
                }
                .help("显示或隐藏隐藏文件")

                Button {
                    model.showInspector.toggle()
                } label: {
                    Label("检查器", systemImage: "sidebar.right")
                }
                .help("显示或隐藏检查器")

                Button {
                    model.reload()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .help("刷新")
            }
        }
        .task { model.reload() }
        .onChange(of: model.sidebarSelection) { _, newValue in
            guard let url = newValue, url.standardizedFileURL != model.currentURL else { return }
            model.go(to: url)
        }
        .alert(
            "无法打开文件夹",
            isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )
        ) {
            Button("好", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}
