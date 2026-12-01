# Antigrav

基于 **Apple macOS 原生设计语言（SwiftUI + Liquid Glass + WebKit）** 打造的超轻量 Antigravity (`agy acp`) 桌面客户端。

## 核心特性

- **极速轻量**：纯原生 Swift 编译，打包 `.dmg` 约 1.5 MB，无 Electron 沉重感与卡顿。
- **macOS 原生 Liquid Glass 美学**：`NavigationSplitView` 原生毛玻璃侧栏、统一工具栏与悬浮玻璃质感输入胶囊，提供 **跟随系统 / 护眼暖纸 / 深邃暗夜** 三套阅读主题与字号缩放。
- **完整会话管理**：直连本机 `agy acp`（复用本地登录态、插件与 Skills），支持切换工作区、当前目录 / 全部会话筛选、搜索与恢复历史会话、`⌘N` 新建对话。
- **论文与技术阅读友好**：实时流式渲染 Markdown、**KaTeX 数学公式**（`$...$` / `$$...$$` / `\(...\)` / `\[...\]`）、**Mermaid 图表**、本地图片与 `⌘V` 贴图预览（点击灯箱放大）。
- **随时切换配置**：底部原生下拉胶囊随时切换模型、思考等级与执行模式，输入框打字无需清空；支持原生工具权限确认卡片。
- **内置 GitHub Release 更新通道**：支持启动时自动检测与手动点击「检查更新…」，发现新版本可一键下载 `.dmg` 并自动打开安装。

## 本地构建与打包

需要 macOS 15+ 与 Swift 6 工具链，且本机已安装并登录 `agy` CLI：

```bash
bash ./build_dmg.sh
```

产物位于 `dist/Antigrav.app` 与 `dist/Antigrav.dmg`。

## 发布新版本

推送 `v*` 格式的 Tag 即可通过 GitHub Actions 自动编译打包并发布 Release：

```bash
git tag v0.2.0
git push origin v0.2.0
```
