# M0 技术验证记录

日期：2026-12-12
环境：MacBook Pro（Intel Core i7-9750H，6 核，16 GB），macOS 26.5.1，APFS，
release 构建（`./build.sh`，ad-hoc 签名）。

> 测量时本机同时运行 DSH、Chrome 与 WindowServer，CPU 并不空闲；下表的绝对值是
> **上限参考**，不是空闲机器的最终数字。复测应在关闭其他应用后进行。

## 1. 退出标准

PRD 10.1：M0 的退出标准是「基准达标（4.3 前四项）」+「`build.sh` + CI 发布流程跑通
（含 ad-hoc 签名）」。4.3 前四项：

| 场景 | Intel 预算 |
| --- | --- |
| 冷启动到可交互 | ≤ 1.5 s |
| 1,000 项目录首屏 | ≤ 100 ms |
| 10,000 项目录首屏 | ≤ 300 ms |
| 100,000 项目录首屏 + 可滚动 | ≤ 2.0 s |

另记录了 4.3 的常驻内存（≤ 400 MB，10 万项）与列表指标作为参考。

## 2. 方法

- 目录基准：`APP_BENCHMARK=1 APP_DIR_BENCHMARK_PATH=<dir>`，同一目录连续读取 3 次，
  取最好和最差；读取包含 `getattrlistbulk` 解析与一次名称排序。
- 冷启动：直接运行 app 可执行文件，`APP_LAUNCH_METRICS=1` 从进程启动（`p_starttime`）
  计到 `applicationDidFinishLaunching` 后 200 ms；因此含 200 ms 观察余量。
- 合成基准：`APP_BENCHMARK=1 APP_BENCHMARK_COUNT=100000`，覆盖建列表、排序、
  `reloadData`、首屏单元格、模拟滚动。
- 测试目录：`/tmp/mfm-bench/{1000,10000,100000}`，文件、目录与少量中文名混合
  （每 20 项一个目录，每 97 项一个带「报告」的名字）。

命令：

```bash
# 目录
APP_BENCHMARK=1 APP_DIR_BENCHMARK_PATH=/tmp/mfm-bench/100000 \
  ~/Applications/MyFileManager.app/Contents/MacOS/MyFileManager

# 冷启动
APP_LAUNCH_METRICS=1 ~/Applications/MyFileManager.app/Contents/MacOS/MyFileManager

# 合成
APP_BENCHMARK=1 APP_BENCHMARK_COUNT=100000 \
  ~/Applications/MyFileManager.app/Contents/MacOS/MyFileManager
```

## 3. 结果

### 3.1 目录加载（release，3 次取最好/最差）

| 目录 | 最好 | 最差 | RSS |
| --- | --- | --- | --- |
| 1,000 项 | 53 ms | 127 ms | 23 MB |
| 10,000 项 | 590 ms | 890 ms | 37 MB |
| 100,000 项 | 6.27 s | 7.05 s | 132 MB |

同一 10 万项目录在机器较空闲时曾测得 3.9–4.4 s；差异来自 CPU 占用与文件缓存，
报告取较慢的一组作为保守值。

### 3.2 冷启动

5 次：1725、2162、1985、2094、2933 ms（最后一次在 Spotlight 扫描 10 万文件期间）。
含 200 ms 观察余量。空闲时段约 1.7–2.2 s。

### 3.3 合成 100k 列表（release）

| 指标 | 结果 |
| --- | --- |
| 合成 10 万项 | 1.5 s |
| 名称排序 | 1.0 s |
| `reloadData` | 24–39 ms |
| 首屏 60 个单元格 | 14 ms（后续命中缓存 < 1 ms） |
| 模拟滚动 300 步 | 0.44–0.57 s |

## 4. 判定

| 项目 | 预算 | 实测 | 结论 |
| --- | --- | --- | --- |
| 冷启动 | 1.5 s | 1.7–2.9 s | 未过（约 13–93%） |
| 1,000 项 | 100 ms | 53–127 ms | 边缘，冷缓存未过 |
| 10,000 项 | 300 ms | 590–890 ms | 未过 |
| 100,000 项 | 2.0 s | 3.9–7.0 s | 未过 |
| 常驻内存 100k | 400 MB | 132 MB | 通过 |

**结论：技术 PoC 全部跑通；性能门禁在这台 Intel 开发机上未闭合。** M0 不宣称完成，
需在空闲机器/Apple Silicon 上复测，并把 10 万项加载改成渐进式。

## 5. 分析与已做优化

- 10 万项耗时构成（profile 测得）：解析约 1.5 s，名称排序约 2.0 s，UI 首屏约 30 ms。
- 排序是主要成本：`FileSort` 每次比较调用 `localizedStandardCompare`，10 万项约
  170 万次比较。合成数据 1.0 s，真实数据含目录分支与中英文混合约 2.0 s。
- 已移除 `AppModel.reload` 中多余的第二遍排序：`DirectoryLister` 返回的就是
  文件夹优先、名称升序，默认排序不再重复排 10 万项。
- 可继续做的优化（未在本轮实施）：
  1. 渐进式加载：`getattrlistbulk` 每读一批就上屏，首批 < 300 ms，再后台归并排序。
  2. 为名称排序预生成 collation key，避免每次比较走 ICU 桥接。
  3. 目录包判断（`isPackageDirectory`）目前每个目录一次 Foundation 调用，可改为
     FinderInfo/UTType 快路径。

## 6. 发布流程 dry run

| 步骤 | 结果 |
| --- | --- |
| `./build.sh --universal` | 通过，`lipo -info` = x86_64 + arm64 |
| `codesign --verify --deep --strict` | 通过（ad-hoc，satisfies Designated Requirement） |
| `ditto` 打包 + `SHA256SUMS` | 通过，zip 2.1 MB，`shasum -c` OK |
| 解压后再次验签 | 通过 |
| `spctl -a -t exec` | rejected，符合 ad-hoc 未公证预期；用户需按 README 的 Gatekeeper 指引 |
| GitHub Actions | 未执行：仓库尚无 remote / tag；`ci.yml`、`release.yml` 已可解析，待首个 tag 验证 |

## 7. 下一步

1. 在空闲机器和 Apple Silicon 上重跑本记录的命令，确认 Intel 数字是否受负载影响。
2. 实现渐进式目录加载，目标 10 万项首批 < 300 ms、全量 < 2 s。
3. 有 remote 后推 `v0.1.0` tag，跑通 CI/release，把 release 资产与 SHA256SUMS 对上。
4. 性能门禁闭合前，M0 状态记为「技术验证完成、性能待达标」。
