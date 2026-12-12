import AppKit
import SwiftUI

struct TabBarView: View {
    @Bindable var model: AppModel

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

            // Always visible: a hover-only button kept disappearing when the
            // pointer crossed the title/button boundary. The space is permanent
            // so the chip never resizes.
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
            .opacity(active ? 0.9 : 0.55)
            .help("Close Tab")
        }
        .frame(height: 32)
        .background(active ? Color(nsColor: .controlBackgroundColor) : .clear)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(.tint)
                .frame(height: 2.5)
                .opacity(active ? 1 : 0)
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
