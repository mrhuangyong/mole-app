# Mole Desktop

基于 [tw93/Mole](https://github.com/tw93/Mole)（GPL-3.0）开源 CLI 的 **macOS 原生桌面端**，复刻官方付费 App 的五大功能：清理、软件、优化、分析、状态，外加菜单栏仪表盘与 Mole 图标菜单。

> 本项目不重新实现清理/卸载的安全逻辑，而是把 `mo` CLI 的机器可读输出（`--json` / `--watch` NDJSON / `--list` / `--dry-run`）封装成原生 UI。所有破坏性操作默认移入废纸篓，可恢复。

## 功能

| 标签页 | 能力 | 数据来源 |
|---|---|---|
| 清理 | dry-run 预览、分组明细、执行、历史 | `mo clean --dry-run` + `~/.config/mole/clean-list.txt` + `mo history --json` |
| 软件 | 已安装列表、图标/大小/版本/活跃状态、搜索排序、批量卸载（PTY 确认） | `mo uninstall --list` + `mo uninstall` |
| 优化 | 维护任务预览与执行、完成页 | `mo optimize --dry-run` / `mo optimize` |
| 分析 | 面包屑导航、treemap、最大文件、Finder 显示、移到废纸篓 | `mo analyze --json` |
| 状态 | 健康度/CPU/GPU/内存/电池/磁盘/网络/风扇卡片、进程表 | `mo status --watch`（NDJSON 实时流） |
| 菜单栏 | 健康分 + 紧凑仪表盘 + 统计 | 同上 + `mo history --json` |

## 构建与运行

```bash
# 需要 Xcode / Swift 工具链与已安装的 mo（brew install mole）
swift build
swift test                      # 解析器单测（fixture 来自真实 mo 输出）
bash scripts/build_app.sh       # 产出 build/Mole.app（ad-hoc 签名）
open build/Mole.app
```

无 GUI 冒烟：

```bash
.build/debug/mole-tool status
.build/debug/mole-tool apps
.build/debug/mole-tool clean-preview
```

## 架构

- `Sources/MoleKit` — 与 UI 无关的封装层：`MoleLocator`（发现 mo）、`CommandRunner`/`ProcessStream`（posix_spawn + setsid，整组 kill）、`PTYSession`（交互确认）、各 Client 与 Codable 模型、文本解析器。
- `Sources/MoleApp` — SwiftUI 主应用 + 菜单栏 `NSStatusItem`。
- `Sources/mole-tool` — 命令行冒烟工具。
- `Tests/MoleKitTests` — 用 `scripts/capture_fixtures.sh` 抓取的真实输出做解析器单测。

## 安全设计

- 删除一律走 Mole 默认回收站模式（`MOLE_DELETE_MODE=trash`）。
- 任何破坏性操作前展示 dry-run 清单 + 二次确认。
- 提权复用 Mole 的 GUI 密码对话框（osascript），密码不存储。
- 分析页「移到废纸篓」有保护路径清单，浅层/系统路径拒绝。

## 许可

GPL-3.0。Mole 上游为 [tw93/Mole](https://github.com/tw93/Mole)，分发本应用须遵守 GPL-3.0（见 NOTICE 与 LICENSE）。