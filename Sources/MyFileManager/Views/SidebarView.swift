import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        SidebarTable(
            selection: $model.sidebarSelection,
            favorites: SidebarLocation.favorites,
            volumes: model.volumes,
            bookmarks: model.bookmarks,
            onDrop: { urls, target, move in
                model.importItems(urls, into: target, move: move)
            },
            onRemoveBookmark: { model.removeBookmark($0) }
        )
    }
}
