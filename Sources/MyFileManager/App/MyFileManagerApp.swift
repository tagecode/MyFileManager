import AppKit
import SwiftUI

@main
struct MyFileManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @AppStorage("appearance") private var appearanceRaw = Appearance.system.rawValue

    var body: some Scene {
        Window("摸鱼文件管理器", id: "main") {
            ContentView(model: model)
                .preferredColorScheme(Appearance(rawValue: appearanceRaw)?.colorScheme)
                .frame(minWidth: 900, minHeight: 520)
        }
        .defaultSize(width: 1120, height: 720)
        .windowToolbarStyle(.unified)
        .commands { appCommands }

        Settings {
            SettingsView()
                .preferredColorScheme(Appearance(rawValue: appearanceRaw)?.colorScheme)
        }
        .windowResizability(.contentSize)
    }

    @CommandsBuilder
    private var appCommands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("打开…") {
                model.chooseFolderOrFile()
            }
            .keyboardShortcut("o")

            Button("刷新") {
                model.reload()
            }
            .keyboardShortcut("r")
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button("查找") {
                model.focusSearch()
            }
            .keyboardShortcut("f")
        }

        CommandMenu("前往") {
            Button("返回") {
                model.goBack()
            }
            .keyboardShortcut("[")
            .disabled(!model.canGoBack)

            Button("前进") {
                model.goForward()
            }
            .keyboardShortcut("]")
            .disabled(!model.canGoForward)

            Button("上层文件夹") {
                model.goUp()
            }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(model.currentURL.path == "/")

            Divider()

            Button("主目录") {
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
