import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        SidebarTable(
            selection: $model.sidebarSelection,
            favorites: SidebarLocation.favorites,
            volumes: SidebarLocation.volumes,
            onDrop: { urls, target, move in
                model.importItems(urls, into: target, move: move)
            }
        )
    }
}
