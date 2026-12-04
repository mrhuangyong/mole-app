# Mole Desktop 完整复刻路线图（对标官方 Mole v1.22.0）

> 把本文档交给接手的 agent 即可继续开发。先读「约束与红线」与「验证」再动手。
> 生成于 2026-12-04，依据官方 App（com.tw93.MoleApp v1.22.0）的本地化字符串（1830 键）、更新日志（24 版）、二进制符号（REA）与分析页截图。

## 0. 目标与约束

mole-app 是开源 `mo` CLI（GPL-3.0）的原生 macOS 前端。官方付费 App 功能远多于当前克隆（约 70 个功能域）。本路线图把「完整复刻官方界面与体验」拆成 P0→P3 四阶段，逐阶段实施、逐阶段验收。

**不复刻（商业模块）**：许可/激活/支付系统（`license.*` 61 键、DodoPayments、设备限额、试用）、非官方构建检测。克隆是开源前端，不做付费 gating。

**红线**：
- GPL-3.0：保留 LICENSE/NOTICE；只 shell out 上游 `mo`，不拷贝其源码；分发须同许可。
- 安全默认：删除走回收站（`MOLE_DELETE_MODE=trash`）；破坏性操作先 dry-run 预览 + 二次确认；密码只经 stdin 传给 sudo，不存储。
- UI 文案中文；视觉对齐官方（深色、每标签页不同底色、胶囊标签栏、白色主按钮）。

**对标说明**：本机 `/Applications/Mole.app` 为重打包版（含 macked.app.dylib），功能分析有效；复刻时避开其许可/付费与「非官方检测」逻辑。

## 1. 克隆现状（已完成并验证）

- `swift build` 无错误；`swift test` 9/9 通过；`bash scripts/build_app.sh` 产出 `build/Mole.app`。
- MoleKit：Locator / CommandRunner / ProcessStream / PTYSession / Models / StatusClient / MaintenanceClients / UninstallClient / AnalyzeClient / SudoHelper。
- MoleApp：五标签基础（清理/软件/优化/分析/状态）、菜单栏 Popover、设置（仅 mo 路径）、🦫 菜单（10 动作）、扫描进度、分组三态、白名单排除、treemap、进程详情 Sheet。

## 2. 差距总览（⭐=克隆完全缺失）

- **A 软件页**：⭐更新子页（5 通道：Homebrew/MAS/Sparkle/Electron/网站）、⭐启动项子页（4 组 8 类）、⭐命令行工具分区、⭐残留检测（40+ 类型/20 证据）、浏览器资料保护、卸载建议、官方卸载器、12 维筛选。
- **B 设置页**：⭐3 标签 11 分组、⭐7 全局快捷键录制器、⭐白名单管理 UI、开机自启、缓存删除模式、系统助手管理、菜单栏 3 指标槽+13 数据源、runner 设置、3 组通知、11 语言。
- **C 缺失模块**：⭐AI 工具清理（128 键）、⭐8 小工具（清洁屏幕/风扇降温/电池充电保护/显示器开关/隐藏桌面/保持常亮/访达剪切/WiFi 低延迟）、⭐网络详情+测速、系统诊断 Doctor、开机引导、What's New。
- **D 清理页**：⭐四态安全分级（safe/review/blocked/manual）、占用 App 拦截+强退、Parallels 回收、存储价值折算、13 跳过+9 失败原因。
- **E 优化页**：18 任务 + 4 组 + 小毛病修复分区（输入法/通知/Spotlight/通用剪贴板）。
- **F 分析页**：⭐洞察分析（大小/时间/类型）、17 文件类型、空间增长追踪、磁盘口径 12 说明、多选+复制命令。
- **G 状态页**：⭐健康度评分+10 扣分因子、⭐进程解释器（~45 键）、SMC 传感器 50 行、闲置进程批量停止。
- **H 菜单栏**：⭐快捷操作区、进程 quickFix（5 保护类型）、累计统计 footer、内嵌测速、开机自启胶囊。
- **I 基础设施**：⭐操作串行化队列、FolderNotes 识别库、11 语言本地化、Sparkle 自更新。

## 3. 分阶段计划

### P0 · 软件页语义完整 + 设置基础（对应 HANDOFF 待办 #1/#2/#8）

**目标**：软件页补「更新」「启动项」子分段；设置页重构（开机自启/白名单）。

新增 MoleKit：
- `BrewClient.swift`：`BrewOutdatedPackage{name,installed,latest,kind}`；`outdated()`（`brew outdated --json` 宽松解析；brew 路径 /opt/homebrew→/usr/local）；`upgradeAll()`（`brew upgrade`，确认门控）。
- `StartupItemsClient.swift`：`StartupItem{label,path,source,program,runAtLoad,disabled,programExists,kind}`；`list()` 扫 `~/Library/LaunchAgents`+`/Library/LaunchAgents`+`/Library/LaunchDaemons` plist + System Events 登录项（BTM `sfltool dumpbtm` 需 root，留 P3）。
- `UpdateChecker.swift`：`GitHubRelease{tagName,htmlUrl,body}`；`latestRelease()`（`api.github.com/repos/tw93/Mole/releases/latest`，UserDefaults 缓存 <1h，403 降级）。

新增 MoleApp：`SoftwareUpdatesView.swift`、`SoftwareStartupView.swift`。
修改：`SoftwareView.swift`（SoftwareSection 分段：卸载/更新/启动项）；`MenuBarController.swift` SettingsView（3 标签 通用/菜单栏/工具 + 开机自启 `SMAppService.mainApp` + 白名单读写 `~/.config/mole/whitelist`）；`MainWindow.swift` checkUpdate() 真实查询。

**验收**：三分段切换；更新列表显示 installed→latest；启动项列表带来源徽章+程序缺失告警；开机自启开关生效；白名单增删持久化；`swift build && test` 绿；`mole-tool updates/startup` 冒烟。

### P1 · 高频日常 + 可信度

**目标**：菜单栏快捷操作/quickFix/统计；清理页四态安全+占用拦截；状态页健康度+进程解释器。

新增 MoleKit：`HealthScore.swift`（评分+10 扣分因子）；`ProcessExplainer.swift`（进程元数据：lsof/launchctl/ps）。
修改 MoleApp：`MenuBarController.swift` MenuPopover（快捷操作区、进程一键停止、累计统计、开机自启胶囊）；`CleanView.swift`（四态安全、占用拦截+强退、跳过/失败原因、存储价值折算、复制清单给 Agent）；`StatusView.swift`（健康度、进程解释器、闲置进程）。

**验收**：菜单栏快捷操作可用；清理四态分级+拦截提示；状态健康度+进程「为什么在运行」；测试绿。

### P2 · 已有模块深度对齐

**目标**：优化页 18 任务+修复分区；分析页洞察/类型/增长/口径；7 快捷键录制器。

修改：`OptimizeView.swift`（对齐官方 18 任务名+4 组+小毛病修复分区）；`AnalyzeView.swift`（洞察、17 文件类型、增长追踪、磁盘口径、多选+复制命令、最大文件分区）；新增 `ShortcutRecorder.swift`（7 全局快捷键，需 CGEventTap/Carbon 全局热键基础设施）。

**验收**：优化任务名对齐官方；分析侧栏三维洞察+类型分类；快捷键录制生效。

### P3 · 独立工具 + 大模块

**目标**：8 小工具；Doctor/测速；AI 工具清理。

- 8 小工具（各自独立、权限降级提示）：清洁屏幕（需辅助功能）、风扇降温（SMC，需 helper）、电池充电保护（需 helper）、显示器开关、隐藏桌面、保持常亮、访达剪切（需辅助功能）、WiFi 低延迟（需管理员）。
- Doctor（7 分区+8 问题检测+复制报告）、网络测速（下载/上传/延迟/满载延迟、按 App 网速）。
- AI 工具清理（128 键）——体量大，单独排期。
- 特权助手：官方用 XPC systemhelper（SMJobBless）；克隆可用 SudoHelper 轻量替代；风扇/电池/WiFi 需 SMC/AWDL。

**验收**：各工具独立可用+权限降级提示；Doctor 报告可复制。

## 4. 验证（每阶段通用）

```bash
cd /Users/mrhua/projects/aieditor/mole-app
swift build && swift test          # 全绿
bash scripts/build_app.sh          # 产出 build/Mole.app
open build/Mole.app                # 用户肉眼确认视觉/交互
.build/debug/mole-tool <subcmd>    # 相关冒烟命令
```

破坏性流程（卸载/清理/优化/升级）务必先 dry-run + 二次确认，用一次性测试对象验证，勿拿真实 App 试。

## 5. 当前进度

- [x] 对标分析（官方 v1.22.0 功能清单 + 差距分析）
- [ ] P0 软件页更新/启动项 + 设置基础
- [ ] P1 高频日常 + 可信度
- [ ] P2 已有模块深度对齐
- [ ] P3 独立工具 + 大模块