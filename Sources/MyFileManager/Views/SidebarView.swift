import SwiftUI

struct SidebarView: View {
    @Bindable var model: AppModel

    var body: some View {
        SidebarTable(
            selection: $model.sidebarSelection,
            favorites: SidebarLocation.favorites,
            volumes: model.volumes,
            bookmarks: model.bookmarks,
            tags: model.availableTags,
            selectedTag: model.selectedTag,
            onSelectTag: { model.selectedTag = $0 },
            onDrop: { urls, target, move in
                model.importItems(urls, into: target, move: move)
            },
            onRemoveBookmark: { model.removeBookmark($0) },
            onMoveBookmark: { model.moveBookmark($0, to: $1) }
        )
    }
}
