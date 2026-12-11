import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.sidebarSelection) {
            Section("个人收藏") {
                ForEach(SidebarLocation.favorites) { location in
                    row(location)
                }
            }
            Section("位置") {
                ForEach(SidebarLocation.volumes) { location in
                    row(location)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ location: SidebarLocation) -> some View {
        Label(location.name, systemImage: location.symbol)
            .tag(location.id)
    }
}
