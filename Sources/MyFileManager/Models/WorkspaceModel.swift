import Foundation
import Observation

@MainActor
@Observable
final class WorkspaceModel {
    enum Side { case left, right }

    let leftPane = AppModel()
    let rightPane = AppModel()
    var activeSide: Side = .left
    var showSecondPane = false

    var activeModel: AppModel {
        activeSide == .left ? leftPane : rightPane
    }

    var otherModel: AppModel {
        activeSide == .left ? rightPane : leftPane
    }

    func activate(_ side: Side) {
        activeSide = side
    }

    func toggleSecondPane() {
        showSecondPane.toggle()
        if !showSecondPane { activeSide = .left }
    }

    func switchPane() {
        guard showSecondPane else { return }
        activeSide = activeSide == .left ? .right : .left
    }

    func copySelectionToOtherPane(move: Bool) {
        guard showSecondPane else { return }
        let destination = otherModel.currentURL
        if move {
            activeModel.moveSelection(to: destination)
        } else {
            activeModel.copySelection(to: destination)
        }
    }
}
