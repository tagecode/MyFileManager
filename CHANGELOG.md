# Changelog

## 0.1.0 — 2026-12-12

首个 M0 骨架。

- 三栏窗口：侧栏、NSTableView 文件列表、检查器
- 真实目录浏览、前进后退、上层目录、隐藏文件、排序、刷新
- FSEvents 监听当前目录
- 空格快速预览（Quick Look）
- `getattrlistbulk` 目录读取，20k 文件从 12 s 降到约 1.1 s
- Kit 单元测试与 100k 项性能探针
- 构建脚本、GitHub Actions CI / Release 骨架
