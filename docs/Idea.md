# 想法

macOS 上的 finder 个人感觉很不好用，想开发一个更好用的文件管理器，足以媲美 Windows 系统的文件管理器。

### 技术

打算采用混合方案，以 SwiftUI 为主，AppKit 为辅。比如：用 SwiftUI 搭建整体布局（NavigationSplitView 三栏结构、工具栏、设置界面、侧边栏），用 AppKit 或 NSViewRepresentable 包裹核心的文件列表视图（如基于 NSTableView 的高性能列表）。

### Skill

npx skill4agent add daveebbelaar/bama new-mac-app
