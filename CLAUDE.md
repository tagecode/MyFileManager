# MyFileManager

原生 macOS 文件管理器（摸鱼文件管理器）。SwiftUI 外壳 + AppKit `NSTableView` 文件列表。
单进程、无服务端、不联网。满足 macOS 15+，在 macOS 26 上开发。

## 目录

- `Sources/MyFileManager/` App 层：`App/` 入口与菜单、`Models/` 应用状态、`Views/` SwiftUI 视图、
  `Bridge/` AppKit 桥接、`Services/` FSEvents 监听、`Benchmark.swift` 性能探针。
- `Sources/MyFileManagerKit/` 无 UI 的模型、目录读取、排序；`Tests/MyFileManagerKitTests/` 只测这里。
- `Package.swift` SwiftPM（Swift 6.2，macOS 15），没有 Xcode 工程。
- `build.sh` 构建、签名、安装到 `~/Applications/MyFileManager.app`。
- `docs/Prd.md` 需求文档，功能范围以它为准。
- `Icon/AppIcon.icon` 图标源文件；`tools/make_icon.sh` 编译为 Assets.car + icns。

## 构建与检查

- 构建 + 安装：`./build.sh`，`--open` 重启打开，`--universal` 双架构。
- 单元测试：`swift test --scratch-path ~/Library/Developer/MyFileManager/test-build`。
- 性能：`APP_BENCHMARK=1 ~/Applications/MyFileManager.app/Contents/MacOS/MyFileManager`。
- 一个改动完成的标准：构建无错误、测试通过、没有新增警告；UI 改动要实际打开窗口看浅色和深色。

## 规则

- 目录列表是 AppKit `NSTableView`，不要换成 SwiftUI `List`；10 万项是硬指标。
- 磁盘、权限、排序等逻辑放 Kit，保持可测；App 层只做状态与视图。
- 不引入第三方依赖，除非 PRD 9.13 已列出。
- 用系统控件与 SF Symbols；不硬编码颜色、圆角；间距走 4 pt 网格。
- 每个操作都要有菜单项和快捷键入口。
- 删除/覆盖类操作以后必须走 PRD 7.4 的确认规则；M0 尚无写操作。
