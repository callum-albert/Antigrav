# Antigrav

基于 **Apple macOS 原生设计语言（SwiftUI + Liquid Glass + AppKit）** 打造的超轻量 Antigravity (`agy acp`) 桌面客户端。

## 核心特性

- **极速轻量**：纯原生 Swift 编译，打包 `.dmg` 约 1.5 MB，无 Electron 沉重感与卡顿。
- **macOS 原生 Liquid Glass 美学**：`NavigationSplitView` 原生毛玻璃侧栏、统一工具栏与悬浮玻璃质感输入胶囊，提供 **跟随系统 / 护眼暖纸 / 深邃暗夜** 三套阅读主题与字号缩放。
- **完整会话管理**：直连本机 `agy acp`（复用本地登录态、插件与 Skills），支持切换工作区、当前目录 / 全部会话筛选、搜索与恢复历史会话、`⌘N` 新建对话。
- **原生聊天阅读**：支持流式 Markdown、表格、代码复制、图片灯箱和轮次导航。数学公式与 Mermaid 图表以源码显示。
- **工作区文件**：点击标题栏文件夹浏览目录，或从聊天文件链接与工具位置打开文档。PDF 使用 PDFKit，办公文档使用系统快速查看。UTF-8 文本支持编辑保存，Markdown 可切换源码、预览和分栏。
- **随时切换配置**：底部原生下拉胶囊随时切换模型、思考等级与执行模式，输入框打字无需清空；支持原生工具权限确认卡片。
- **内置 GitHub Release 更新通道**：支持启动时自动检测与手动点击「检查更新…」，发现新版本可一键下载 `.dmg` 并自动打开安装。

## 本地构建与打包

需要 macOS 15+ 与 Swift 6 工具链，且本机已安装并登录 `agy` CLI：

```bash
bash ./build_dmg.sh
```

安装镜像位于 `dist/Antigrav.dmg`。

## 发布新版本

本机使用 macOS 27 原生 SDK 编译并一键发布到 GitHub Release（保留完整 Liquid Glass 效果）：

```bash
bash ./release.sh v0.2.0
```
