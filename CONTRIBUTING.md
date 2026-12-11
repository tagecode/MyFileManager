# Contributing

1. 先读 [docs/Prd.md](docs/Prd.md)，功能范围以它为准。
2. 逻辑写进 `MyFileManagerKit` 并配测试；AppKit/SwiftUI 留在 `MyFileManager`。
3. 构建：`./build.sh`；测试：`swift test --scratch-path ~/Library/Developer/MyFileManager/test-build`。
4. 提交信息说明「用户现在能做什么」，例如 `Add hidden-file toggle to the toolbar`。
5. 提交前跑测试，确认没有新增编译警告。
6. 不引入第三方依赖，除非 PRD 9.13 已列出并在 PR 里说明理由。
