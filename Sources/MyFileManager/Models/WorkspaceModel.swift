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

    /// Left pane fraction of the content width. Persisted across relaunches.
    var splitFraction: Double {
        didSet {
            let clamped = min(max(splitFraction, 0.25), 0.75)
            if clamped != splitFraction { splitFraction = clamped; return }
            UserDefaults.standard.set(clamped, forKey: "pane.splitFraction")
        }
    }

    init() {
        let stored = UserDefaults.standard.double(forKey: "pane.splitFraction")
        splitFraction = stored == 0 ? 0.5 : min(max(stored, 0.25), 0.75)
    }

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
            let sources = activeModel.selectedItems.map(\.id)
            Task { await TransferCenter.shared.enqueueResolved(sources, to: destination) }
        }
    }
}
