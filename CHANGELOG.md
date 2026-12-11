# Changelog

## 0.1.0 — 2026-12-12

首个 M0 骨架。

- 三栏窗口：侧栏、NSTableView 文件列表、检查器
- 真实目录浏览、前进后退、上层目录、隐藏文件、排序、刷新
- FSEvents 监听当前目录
- 当前文件夹即时搜索（⌘F，名称过滤，空态可清除）
- 空格快速预览（Quick Look）
- 中英双语界面，跟随系统语言，默认英文；应用名随语言本地化
- 本地化结构：String Catalog + InfoPlist.strings，CI 校验键集合与硬编码
- 自绘「摸鱼」应用图标（Icon Composer 双层玻璃，鱼形镂空）
- `getattrlistbulk` 目录读取，20k 文件从 12 s 降到约 1.1 s
- Kit 单元测试与 100k 项性能探针
- 构建脚本、GitHub Actions CI / Release 骨架
- 目录级 / RSS / 冷启动基准与 M0 验证记录（`docs/M0-verification.md`）
- 默认排序去掉一次重复的 10 万项排序
