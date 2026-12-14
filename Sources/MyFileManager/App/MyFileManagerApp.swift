import AppKit
import SwiftUI

@main
struct MyFileManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var workspace = WorkspaceModel()
    private var model: AppModel { workspace.activeModel }
    @AppStorage("appearance") private var appearanceRaw = Appearance.system.rawValue
    @AppStorage("preview.showThumbnails") private var showThumbnails = true

    var body: some Scene {
        Window("MyFileManager", id: "main") {
            ContentView(workspace: workspace)
                .preferredColorScheme(Appearance(rawValue: appearanceRaw)?.colorScheme)
                .frame(minWidth: 900, minHeight: 520)
        }
        .defaultSize(width: 1120, height: 720)
        .windowToolbarStyle(.unified)
        .commands { appCommands }
        .commands {
            CommandGroup(after: .sidebar) {
                Button("Transfer Queue…") {
                    NotificationCenter.default.post(name: .showTransferQueue, object: nil)
                }
                .keyboardShortcut("j", modifiers: [.option, .command])

                Button("Pause Transfers") {
                    NotificationCenter.default.post(name: .pauseTransfers, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.option, .command])

                Button("Resume Transfers") {
                    NotificationCenter.default.post(name: .resumeTransfers, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.option, .command, .shift])
            }
        }

        Settings {
            SettingsView()
                .preferredColorScheme(Appearance(rawValue: appearanceRaw)?.colorScheme)
        }
        .windowResizability(.contentSize)
    }

    private func columnTitle(_ key: String, _ id: String) -> String {
        (model.hiddenColumns.contains(id) ? "" : "✓ ") + String(localized: String.LocalizationValue(key))
    }

    @CommandsBuilder
    private var appCommands: some Commands {
        CommandGroup(replacing: .undoRedo) {
            Button(model.undoMenuTitle) { model.performUndo() }
                .keyboardShortcut("z")
                .disabled(!model.canUndo)
            Button(model.redoMenuTitle) { model.performRedo() }
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!model.canRedo)
        }

        CommandGroup(replacing: .newItem) {
            Button("New Tab") {
                model.newTab()
            }
            .keyboardShortcut("t")

            Button("Show Second Pane") {
                workspace.toggleSecondPane()
            }
            .keyboardShortcut("d", modifiers: [.command, .control])

            Button("Switch Pane") {
                workspace.switchPane()
            }
            .keyboardShortcut(.tab, modifiers: [.option])
            .disabled(!workspace.showSecondPane)

            Button("Copy to Other Pane") {
                workspace.copySelectionToOtherPane(move: false)
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(!workspace.showSecondPane || model.selection.isEmpty || model.mutation != nil)

            Button("Move to Other Pane") {
                workspace.copySelectionToOtherPane(move: true)
            }
            .keyboardShortcut("x", modifiers: [.command, .shift])
            .disabled(!workspace.showSecondPane || model.selection.isEmpty || model.mutation != nil)

            Button("Add to Sidebar") {
                model.addBookmarkToSidebar()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift])
            .disabled(!model.canAddCurrentFolderToSidebar)

            Button("Remove from Sidebar") {
                model.removeCurrentFolderFromSidebar()
            }
            .keyboardShortcut("d", modifiers: [.command, .shift, .option])
            .disabled(!model.canRemoveCurrentFolderFromSidebar)

            Button("Rename Bookmark…") {
                model.renameCurrentBookmark()
            }
            .disabled(!model.canRenameCurrentBookmark)

            Button("Move Bookmark Up") {
                model.moveCurrentBookmark(by: -1)
            }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(!model.canMoveBookmarkUp)

            Button("Move Bookmark Down") {
                model.moveCurrentBookmark(by: 1)
            }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(!model.canMoveBookmarkDown)

            Button("Close Tab") {
                model.closeTab(id: model.activeTabID)
            }
            .keyboardShortcut("w")

            Divider()

            Button("Open…") {
                model.chooseFolderOrFile()
            }
            .keyboardShortcut("o")

            Button("Refresh") {
                model.reload()
            }
            .keyboardShortcut("r")

            Divider()
            Button("Rename") {
                model.requestRename()
            }
            .disabled(model.selection.count != 1 || model.mutation != nil)

            Button("Move to Trash") {
                model.moveSelectionToTrash()
            }
            .keyboardShortcut(.delete, modifiers: .command)
            .disabled(model.selection.isEmpty || model.mutation != nil)

            Button("Delete Immediately…") {
                model.deleteSelectionImmediately()
            }
            .keyboardShortcut(.delete, modifiers: [.command, .option])
            .disabled(model.selection.isEmpty || model.mutation != nil)
        }

        CommandGroup(replacing: .pasteboard) {
            Button("Cut") {
                model.cutSelection()
            }
            .keyboardShortcut("x")
            .disabled(model.selection.isEmpty || model.mutation != nil)

            Button("Copy") {
                model.copySelection()
            }
            .keyboardShortcut("c")
            .disabled(model.selection.isEmpty || model.mutation != nil)

            Button("Paste") {
                model.paste()
            }
            .keyboardShortcut("v")
            .disabled(model.mutation != nil)

            Divider()

            Button("Duplicate") {
                model.duplicateSelection()
            }
            .keyboardShortcut("d")
            .disabled(model.selection.isEmpty || model.mutation != nil)

            Button("Move Items Here") {
                model.paste(move: true)
            }
            .keyboardShortcut("v", modifiers: [.command, .option])

            Divider()

            Button("Select All") {
                model.selectAll()
            }
            .keyboardShortcut("a")
            .disabled(model.visibleItems.isEmpty || model.mutation != nil)
        }

        CommandGroup(after: .toolbar) {
            Toggle("Show Thumbnails", isOn: $showThumbnails)
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find") {
                model.focusSearch()
            }
            .keyboardShortcut("f")

            Button("Search Current Folder") {
                model.searchScope = .folder
                model.focusSearch()
            }
            Button("Search Folder and Subfolders") {
                model.searchScope = .subtrees
                model.focusSearch()
            }
        }

        CommandGroup(after: .windowList) {
            Divider()
            Button("Next Tab") {
                model.nextTab(forward: true)
            }
            .keyboardShortcut(.tab, modifiers: .control)
            .disabled(model.tabs.count < 2)

            Button("Previous Tab") {
                model.nextTab(forward: false)
            }
            .keyboardShortcut(.tab, modifiers: [.control, .shift])
            .disabled(model.tabs.count < 2)

            Divider()
            ForEach(1...9, id: \.self) { number in
                Button(String(localized: "Tab \(number)")) {
                    model.selectTab(index: number - 1)
                }
                .keyboardShortcut(KeyEquivalent(Character("\(number)")))
                .disabled(number > model.tabs.count)
            }
        }

        CommandMenu("Columns") {
            Button(columnTitle("Size", "size")) { model.toggleColumn("size") }
            Button(columnTitle("Date Modified", "modified")) { model.toggleColumn("modified") }
            Button(columnTitle("Kind", "kind")) { model.toggleColumn("kind") }
            Button(columnTitle("Tags", "tags")) { model.toggleColumn("tags") }
        }

        CommandMenu("Go") {
            Button("Back") {
                model.goBack()
            }
            .keyboardShortcut("[")
            .disabled(!model.canGoBack)

            Button("Forward") {
                model.goForward()
            }
            .keyboardShortcut("]")
            .disabled(!model.canGoForward)

            Button("Enclosing Folder") {
                model.goUp()
            }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(model.currentURL.path == "/")

            Divider()

            Button("Go to Folder…") {
                model.focusPathBar()
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])

            Button("Copy Current Path") {
                model.copyCurrentPath()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])

            Divider()

            Button("Home") {
                model.go(to: FileManager.default.homeDirectoryForCurrentUser)
            }
            .keyboardShortcut("h", modifiers: [.command, .shift])
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        if Benchmark.runIfRequested() {
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if LaunchMetrics.isEnabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                LaunchMetrics.reportOnce()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
