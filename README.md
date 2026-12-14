# 摸鱼文件管理器 · MyFileManager

一个自己用、轻、快的原生 macOS 文件管理器。SwiftUI + AppKit，单进程、本地运行，不上传任何文件。

> 当前完成 M0 与 M1 主体：能浏览真实目录、刷新、看详情、双面板、标签页，
> 重命名、废纸篓、永久删除，与 Finder 双向复制/剪切/粘贴，表内与侧栏拖放，
> 传输队列重试/持久化、批量冲突提示与统一撤销/重做、递归搜索、缩略图与隐私设置。
> 功能清单见 [docs/Prd.md](docs/Prd.md)，P0 完成度见 [docs/P0-acceptance.md](docs/P0-acceptance.md)，
> 性能与发布流程实测见 [docs/M0-verification.md](docs/M0-verification.md)。

## 现在能做什么

- 三栏：收藏/位置侧栏、NSTableView 文件列表、详情检查器；支持左右双面板与独立标签
- 标签页：⌘T / ⌘W / ⌃Tab / ⌘1–9，每个标签独立历史、选择、搜索与滚动位置，可拖拽排序；关闭标签可 ⌘Z 撤销，最后标签行为可在设置中选择
- 路径栏：可点击面包屑、中间省略、⌘⇧G 或双击编辑，Tab 补全，⌥⌘C 拷贝当前路径
- 双击或 ⌘↓ 打开、Return 行内重命名、⌘[ / ⌘] / ⌘↑ 前进后退、⌘O 打开、⌘R 刷新
- 隐藏文件开关、按名称/修改时间/大小排序、FSEvents 监听当前文件夹并自动刷新
- 传输队列：跨面板/剪贴板复制进入统一队列，支持暂停、逐项取消、失败重试，队列日志写入 Application Support，重启后以暂停状态恢复
- 菜单撤销/重做覆盖关闭标签、重命名与废纸篓，菜单项显示具体动作名
- 即时搜索：⌘F / ⌥⌘F，150ms 防抖，Esc 或清空按钮退出；底栏显示「过滤后 N / 总 M」
- 递归搜索：搜索框右侧选择「当前 / 子文件夹」，结果平铺并显示位置；后台枚举可取消，显示扫描数量与耗时，跳过 `.git`、`node_modules`、`Library/Caches` 与符号链接，最多 5,000 条；双击结果跳到父目录并选中
- 缩略图：图片/视频/PDF/Office 文件用 `QLThumbnailGenerator` 异步生成，内存与磁盘缓存；列表 16 pt、检查器 64 pt；可在设置或工具栏关闭，超大目录只生成可见行
- 设置：通用（外观、最后标签、缩略图）、隐私（完全磁盘访问状态、诊断开关、清除最近位置/搜索历史/操作日志、内置隐私说明）、关于
- 空格快速预览（Quick Look）
- 重命名：Return 进入编辑，Esc 取消；扩展名变更会确认，非法字符/重名会提示
- ⌘⌫ 移到废纸篓，⌥⌘⌫ 永久删除（二次确认条目数与总大小），统一 ⌘Z / ⇧⌘Z 撤销重做
- 批量移到废纸篓时确认，可勾选“不再询问”；失败项汇总提示
- ⌘C / ⌘X / ⌘V / ⌘D / ⌥⌘V：与 Finder 互操作，复制粘贴同名目标先弹批量冲突决策（保留两者/替换/跳过/取消）；剪切/移动仍自动编号，剪切粘贴后清空剪贴板
- 表格内拖到文件夹行复制（⌘ 拖为移动），文件名区域可直接拖起
- 拖到侧栏「收藏/位置」直接投放；拖出到 Finder/桌面；多选拖拽显示首行与计数角标
- ⌘A 全选；复制/粘贴/拖放在 Finder 与终端之间互通
- 中英双语，跟随系统语言，非中文系统回退英文
- 自绘应用图标：双层玻璃文件夹里挖出一条鱼（Icon Composer 源文件在 `Icon/`）
- `getattrlistbulk` 目录读取：20k 个文件从 12 s 降到约 1.1 s
- 100k 项列表的性能探针（构建、排序、NSTableView reloadData）

隐私：诊断默认关闭，所有记录只保存在本机；说明见 [docs/PRIVACY.md](docs/PRIVACY.md)。

还没做：批量重命名、启动行为/确认策略/语言等高级设置、图标/分栏视图、自动更新。

## 环境

- macOS 15 或更新（开发机为 macOS 26）
- Xcode 26 / Swift 6.2 或更新

## 构建

```bash
./build.sh          # release，安装到 ~/Applications/MyFileManager.app
./build.sh --debug  # debug
./build.sh --open   # 安装后重启并打开
```

多语言资源在 `Localization/`，构建时由 `xcstringstool` 编译进 app。改动文案后跑：

```bash
./tools/check-localization.sh
```

没有 Apple Development 证书时会自动 ad-hoc 签名，本机可用。首次打开如果被 Gatekeeper 拦截，
到「系统设置 → 隐私与安全性」点「仍要打开」，或对 zip 解压后的 app 执行：

```bash
xattr -dr com.apple.quarantine /Applications/MyFileManager.app
```

## 测试与基准

```bash
swift test --scratch-path ~/Library/Developer/MyFileManager/test-build

APP_BENCHMARK=1 "$HOME/Applications/MyFileManager.app/Contents/MacOS/MyFileManager"
APP_BENCHMARK=1 APP_BENCHMARK_COUNT=100000 "$HOME/Applications/MyFileManager.app/Contents/MacOS/MyFileManager"

# 真实目录：对比 resource-values 与 getattrlistbulk 的读取耗时
APP_BENCHMARK=1 APP_BULK_BENCHMARK_PATH=/path/to/folder "$HOME/Applications/MyFileManager.app/Contents/MacOS/MyFileManager"
```

本机（Intel Mac，macOS 26.5，release 构建）100k 项结果：

| 指标 | 耗时 |
|---|---|
| 合成 100k 项 | 1.4 s |
| 排序 100k 项（含本地化比较） | 0.9 s |
| 排序 1k 项 | 5 ms |
| `reloadData`（100k） | 17–21 ms |
| 首屏 60 个单元格创建 | 12 ms |
| 模拟滚动 300 步 | 0.28 s |

真实目录的两阶段加载（APFS，release，2026-12-14）：

| 目录规模 | 首屏（名称；大目录跳过本地化排序） | 后台完整加载 |
|---|---|---|
| 1,000 项 | 20–37 ms | 43 ms |
| 10,000 项 | 70–103 ms | 0.25–0.37 s |
| 100,000 项 | 0.64–0.94 s | 2.9–4.3 s |

真实目录读取（20k 个文件，同一台机器，release）：

| 读取方式 | 耗时 |
|---|---|
| `URL.resourceValues` 逐项读取 | 12.0 s |
| `getattrlistbulk` | 1.06 s |

两种读取的名称、类型、大小、修改时间一致（`mismatched=[]`）。目录级、RSS 与冷启动基准：

```bash
APP_BENCHMARK=1 APP_DIR_BENCHMARK_PATH=/tmp/mfm-bench/100000 \
  "$HOME/Applications/MyFileManager.app/Contents/MacOS/MyFileManager"
APP_LAUNCH_METRICS=1 "$HOME/Applications/MyFileManager.app/Contents/MacOS/MyFileManager"
```

当前机器的实测、门禁判定与优化计划见 [docs/M0-verification.md](docs/M0-verification.md)。
P0 验收矩阵、M1/M2 任务拆解和可运行的 smoke check 见
[docs/P0-acceptance.md](docs/P0-acceptance.md)，入口是 `tools/p0-smoke.sh`。

## 结构

```text
Sources/MyFileManager/        App、视图、AppKit 列表、FSEvents、基准
Sources/MyFileManagerKit/     无 UI 的模型、目录读取、排序
Tests/MyFileManagerKitTests/  Kit 单元测试
docs/                         需求文档、想法、功能草案
tools/                        图标生成与审查
build.sh                      构建、签名、安装
```

## 许可证

MIT，见 [LICENSE](LICENSE)。
