import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: $model.sidebarSelection) {
            Section("Favorites") {
                ForEach(SidebarLocation.favorites) { location in
                    row(location)
                }
            }
            Section("Locations") {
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
