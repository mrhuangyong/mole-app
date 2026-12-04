# Mole Desktop 开发交接提示词（Handoff）

> 把本文档整体交给接手的 agent 即可继续开发。先通读「必读坑」与「验证方法」再动手。

## 0. 你的角色与目标

你是 macOS 桌面应用开发者，接手 **Mole Desktop**：基于开源 CLI [tw93/Mole](https://github.com/tw93/Mole)（GPL-3.0）的**原生 macOS 前端**，复刻官方付费 App 的界面与体验（清理/软件/优化/分析/状态 五标签 + 菜单栏仪表盘 + 🦫 图标菜单）。**不重新实现**清理/卸载的安全逻辑，只封装 `mo` CLI 的机器可读输出为原生 UI。

工作区：`/Users/mrhua/projects/aieditor/mole-app`（已是 git 仓库根，SwiftPM 包）。

## 1. 当前状态（已完成并验证）

- `swift build` 无错误；`swift test` 9/9 通过。
- `bash scripts/build_app.sh` 产出 `build/Mole.app`（ad-hoc 签名），可启动；GUI 内 `mo status --watch` 实时流子进程存活。
- 五标签页 + 菜单栏弹窗 + 设置 + 🦫 菜单均可用。
- 已按用户截图实现：扫描过程实时进度、扫描结果分组三态选择（白名单排除真实生效）、优化过程实时任务清单、分析 treemap 可点击/hover、状态进程详情 Sheet。

## 2. 如何构建与验证

```bash
cd /Users/mrhua/projects/aieditor/mole-app
swift build                      # 编译
swift test                       # 解析器单测（fixture 来自真实 mo 输出）
bash scripts/build_app.sh        # 产出 build/Mole.app
open build/Mole.app              # 启动体验
bash scripts/capture_fixtures.sh # 重新抓取 mo 输出 fixture

# 无 GUI 冒烟（MoleKit 各链路）：
.build/debug/mole-tool status        # 状态快照解析
.build/debug/mole-tool apps          # 应用列表
.build/debug/mole-tool clean-preview # 清理预览解析
.build/debug/mole-tool history       # 历史
.build/debug/mole-tool watch         # StatusClient 流（connection 应为 live）
.build/debug/mole-tool procwatch     # ProcessStream 直跑 mo status --watch
.build/debug/mole-tool ptyecho       # PTYSession 冒烟
```

注意：本机**无屏幕录制权限**，`screencapture` 不可用，视觉验证依赖用户肉眼；进程/数据验证用上面命令与 `ps`。

## 3. 架构与关键文件

```
Sources/MoleKit/            无 UI 封装层（可单测）
  Locator.swift             发现 mo（UserDefaults 覆盖 → 常见路径 → 包内 Resources/mole/bin/mo）
  CommandRunner.swift       一次性进程 + 超时（Foundation Process）
  ProcessStream.swift       posix_spawn + setsid 流式进程，整组 kill
  PTYSession.swift          伪终端子进程（交互确认用）
  Models.swift              StatusSnapshot/AppEntry/AnalyzeOutput/HistoryOutput/Clean* 解析器
  StatusClient.swift        @Observable，--watch NDJSON 流 + 滚动历史 + 自动重连
  MaintenanceClients.swift  clean/optimize 预览与执行、history、白名单排除
  UninstallClient.swift     PTY 驱动卸载确认 + dry-run 预览 + stripANSI
  AnalyzeClient.swift       analyze --json + NSCache TTL + AppInfoProbe(du/mdls/plist)
  SudoHelper.swift          osascript 密码框 + sudo -S -v（密码不存储）
Sources/MoleApp/            SwiftUI 主应用
  MainWindow.swift          @main、AppDelegate、TabBar、🦫 菜单、MoleMenuAction
  Theme.swift               Tab 枚举/配色、AppServices 单例、SizeFormat、card()
  Widgets.swift             Sparkline/CoreBars/Chip/StatCard/BigValue/ProgressBar/HeroButton
  PlanetView.swift          旋转星球 Canvas（earth/mercury）
  CleanView.swift           扫描过程/分组结果/白名单排除/执行/完成
  SoftwareView.swift        应用列表/搜索排序/多选/PTY 卸载/密码框
  OptimizeView.swift        预览/实时清单/完成页
  AnalyzeView.swift         面包屑/侧栏/treemap(hover+点击)/TrashHelper
  StatusView.swift          八卡片+进程表+ProcessDetailSheet
  MenuBarController.swift  NSStatusItem+Popover+SettingsView
Sources/mole-tool/          冒烟 CLI
Tests/MoleKitTests/         FixtureParsingTests + Fixtures/
scripts/                    build_app.sh / capture_fixtures.sh
Resources/Info.plist        bundle 元数据（fit.mole.desktop）
```

`Package.swift` 为 swift-tools 5.9（Swift 5 语言模式，避免 strict concurrency  churn），platform macOS 14。

## 4. mo CLI 接口契约（实测 v1.75.0）

| 命令 | 输出 | 备注 |
|---|---|---|
| `mo status --watch --interval 1s` | NDJSON 流 | 首帧 hardware 为空，后续完整 |
| `mo status --json` | 单次 JSON | 管道即 JSON |
| `mo uninstall --list` | JSON 数组 | 管道自动切 JSON |
| `mo analyze --json <path>` | JSON | entries/large_files/total_size |
| `mo history --json` | JSON | sessions |
| `mo clean --dry-run` | 文本，**结尾一次性输出** | 无逐条流；`--debug` 时 stderr 有相位行（`Cleaning: X, N items`、`=== X ===`）用于进度 |
| `mo clean` | 文本流 | 非 TTY 自动非交互；sudo 走 GUI 对话框 |
| `mo optimize [--dry-run]` | 文本 | 非 TTY 自动跑全部任务；sudo 走 GUI 对话框 |
| `mo uninstall <names>` | 交互 | 需 PTY：等 `confirm, ESC cancel` 发 `\n`；非 TTY 安全退出 rc=3 |

## 5. 必读坑（已踩并修复，勿回退）

1. **posix_spawn 的 envp 传 NULL 会让子进程拿到空环境**，`mo` 的 bash 脚本在 `set -u` 下因 `$HOME` 未定义立即退出（表现为流 0 行）。`ProcessStream`/`PTYSession` 必须始终传当前环境（`environment ?? ProcessInfo.processInfo.environment`）。
2. **`posix_spawnattr_setflags` 参数是 Int16**，不是 Int32。
3. **PTY 的 slave fd 必须在 posix_spawn 之后 close**：file actions 里的 dup2 在 spawn 时才解析 fd，提前 close 会 EBADF。
4. `mo clean --dry-run` 正常输出**不流式**；要进度就用 `--debug` 的 stderr 相位行。
5. 卸载确认必须 PTY；预建立 sudo 缓存（SudoHelper）后 PTY 内不会再弹密码框。
6. Swift/SwiftUI：ViewBuilder 内**不能 `continue`**（用 `if` 包裹）；`ForEach` 的 id 不能用元组 keypath（用 struct+UUID）；`.task(id:)` 需要 Equatable；不透明返回类型需单一表达式。
7. `SizeFormat.bytes(from:)` 带标签；测试 fixture 用 `Bundle.module`（Package.swift 已声明 resources）。

## 6. 约定与红线

- **GPL-3.0**：保留 LICENSE/NOTICE；只 shell out 上游，不拷贝其源码；分发须同许可。
- **安全默认**：删除走回收站（`MOLE_DELETE_MODE=trash` 默认）；破坏性操作先 dry-run 预览 + 二次确认；密码只经 stdin 传给 sudo，不存储；分析页 TrashHelper 有保护路径清单。
- UI 文案中文；视觉对齐官方截图（深色、每标签页不同底色、胶囊标签栏、白色主按钮）。

## 7. 待办（按优先级）

1. **软件页**补「更新」（brew outdated / 版本对比）与「启动项」（LaunchAgents/SMAppService 列表）子视图——目前仅卸载可用。
2. **设置**加开机自启开关（`SMAppService.mainApp`）。
3. **检查更新**改为查 GitHub Releases（tw93/Mole）而非 brew 提示。
4. 清理页扫描**可取消**（当前扫描不可中断）；分析页大目录**增量进度**。
5. 风扇「降温/强冷」可选接 SMC（当前置灰）；GPU 温度本机不可得保持占位。
6. App 图标 `.icns` 与品牌化；分发签名/公证。
7. 测试补 ProcessStream/PTYSession（用 /bin/echo 与假 pty 脚本）与解析器边界用例。
8. 白名单管理 UI（`mo clean --whitelist` 为交互，可改为直接编辑文件 + 校验）。

## 8. 验收方式

每完成一项：`swift build && swift test` 全绿 → `build_app.sh` 重建 → `open build/Mole.app` 由用户肉眼确认视觉/交互 → 相关 mole-tool 命令冒烟。破坏性流程（卸载/清理/优化）务必先 dry-run 并用一次性测试对象验证，勿拿用户真实 App 试。