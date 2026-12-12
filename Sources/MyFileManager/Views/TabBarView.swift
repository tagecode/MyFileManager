import AppKit
import SwiftUI

struct TabBarView: View {
    @Bindable var model: AppModel
    @State private var hoveredID: UUID?

    var body: some View {
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(model.tabs) { tab in
                        chip(tab)
                    }
                }
            }
            Divider().frame(height: 18)
            Button {
                model.newTab()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("New Tab")
        }
        .frame(height: 32)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func chip(_ tab: BrowserTab) -> some View {
        let active = tab.id == model.activeTabID
        let index = model.tabs.firstIndex(where: { $0.id == tab.id }) ?? 0
        return HStack(spacing: 4) {
            Button {
                model.selectTab(id: tab.id)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(model.tabTitle(for: tab))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .padding(.leading, 10)
                .padding(.trailing, 2)
                .frame(maxWidth: 200, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Always reserve the close button's space, otherwise showing it on
            // hover moves the chip under the pointer and the button flickers.
            let showsClose = active || hoveredID == tab.id
            Button {
                model.closeTab(id: tab.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .padding(.trailing, 6)
            .opacity(showsClose ? 1 : 0)
            .allowsHitTesting(showsClose)
            .help("Close Tab")
        }
        .frame(height: 32)
        .background(active ? Color(nsColor: .controlBackgroundColor) : .clear)
        .onHover { inside in
            hoveredID = inside ? tab.id : (hoveredID == tab.id ? nil : hoveredID)
        }
        .contextMenu {
            Button("New Tab") { model.newTab() }
            Button("Close Tab") { model.closeTab(id: tab.id) }
            Divider()
            Button("Close Other Tabs") { model.closeOtherTabs(keeping: tab.id) }
                .disabled(model.tabs.count == 1)
            Button("Close Tabs to the Right") { model.closeTabsToRight(of: tab.id) }
                .disabled(index == model.tabs.count - 1)
        }
        .draggable(tab.id.uuidString)
        .dropDestination(for: String.self) { values, _ in
            guard let raw = values.first, let id = UUID(uuidString: raw) else { return false }
            model.moveTab(id: id, to: tab.id)
            return true
        }
    }
}
