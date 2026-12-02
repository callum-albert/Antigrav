# Antigrav 项目交接文档（Agent Handoff）

## v0.4.0 本地开发进展

主消息流已迁移到 SwiftUI，文档面板已接入 Quick Look、PDFKit 和原生文本编辑。标题栏文件夹按钮、聊天文件链接与工具路径均可打开面板。公式与 Mermaid 以源码呈现。Release 构建已使用 Antigrav Local Dev 签名，安装镜像已通过 hdiutil 校验。长会话滚动、真实 ACP 流式交互和不同办公文件的预览仍需桌面验收。

## v0.3.5 交接基线（历史记录）

> **当时版本**：`v0.3.5`（GitHub Repo：`git@github.com:callum-albert/Antigrav.git`）<br>
> **本地源码目录**：`/Users/callum/Documents/my_project/Antigrav`<br>
> **当前状态**：已完成 `v0.3.5` 发布；代码处于稳定基线，**下一阶段准备进行“消息流去 WebKit 纯原生重构”与“工作区文档预览/轻编辑器接入”**。

---

## 1. 项目简介与不可违背的底线

### 1.1 项目定位
**Antigrav** 是一款基于 **Apple macOS 27 原生设计语言（SwiftUI + AppKit + Liquid Glass）** 打造的超轻量桌面客户端（打包后 DMG 约 **2.4 MB**），作为官方 `agy` CLI（Antigravity ACP Server）的图形界面壳子。

### 1.2 核心红线（必须严格遵守）
1. **纯前端壳子原则**：Antigrav 自始至终只是纯前端 UI 壳子，通过标准 `agy acp`（JSON-RPC over stdio）协议与官方子命令（如 `agy conversations clean --yes <id>`）交互。**绝不对 `agy` CLI 本体、配置、或现有插件（`project-memory`、`tokcost`）做任何侵入式修改**。
2. **macOS 27 原生设计规范**：全面遵循 macOS 27（Tahoe / macOS 26+ SDK）视觉语言，保持贴边分栏、透壁纸侧边栏材质（`NSVisualEffectView`）、交互式 Liquid Glass 胶囊按钮（`.glassEffect(.regular.interactive(), in: Capsule())`）与原生系统表单风格。
3. **本机打包与签名规范**：发版必须在本机执行 `bash ./release.sh vX.Y.Z`（内部调用 `build_dmg.sh`），在 `/tmp` 临时目录组装 `.app` 并使用钥匙串固定证书 `"Antigrav Local Dev"` 签名，以固化 Designated Requirement，防止每次更新后 macOS 重复弹窗申请 TCC 文件夹权限。

---

## 2. 编译环境与工程约束（必读避坑）

1. **Swift 编译环境**：使用 SwiftPM（`Package.swift`，`swift-tools-version: 6.0`，target 使用 `.swiftLanguageMode(.v5)`，最低平台 `.macOS(.v15)`）。
2. **macOS 27.2 CommandLineTools 的 `@State` 宏陷阱**：
   - 本机仅安装了 CommandLineTools（无完整 Xcode），缺少 `SwiftUIMacros.StateMacro` 插件。
   - **绝对不要在 SwiftUI `View` 中使用 `@State` 或 `@AppStorage`**（会导致 `external macro implementation type 'SwiftUIMacros.StateMacro' could not be found` 编译失败）。
   - **替代方案**：使用 `@StateObject` + 轻量 `private final class ...State: ObservableObject`（配合 `@Published`），或直接将状态放在 `AppViewModel` 的 `@Published` 属性中（如 `UserDefaults` 持久化）。
3. **Codesign 扩展属性陷阱**：
   - 项目目录位于 `~/Documents` 下，受 macOS FileProvider / iCloud 扩展属性影响，直接在 `dist/` 组装 `.app` 会导致 `codesign` 报 `resource fork, Finder information, or similar detritus not allowed`。
   - `build_dmg.sh` 已修复为在 `/tmp/antigrav-pkg.XXXXXX` 中组装与签名，再输出 DMG 到 `dist/Antigrav.dmg`。

---

## 3. 当前代码架构（`Sources/Antigrav/`）

| 文件 | 核心职责 |
| :--- | :--- |
| `AntigravApp.swift` | 应用入口、`@NSApplicationDelegateAdaptor`、`WindowGroup`（`.hiddenTitleBar`）、系统菜单栏命令（新建、`⌘K` 快速切换、`⌘S` 侧边栏、`⌘B` `/btw`、主题/字号/思考开关、导出 Markdown `⇧⌘E`）与原生 `Settings` 窗口（`⌘,`）。 |
| `Models.swift` | 核心数据模型：`SessionSummary`、`AuthMethodInfo`、`PlanEntry`、`ConfigOption`、`ModeInfo`、`SlashCommandInfo`、`WorkspaceFileCandidate`、`PendingPermission`、`ToolDiff`、`ToolLocation`、`ToolActivity`、`ChatMessage`、`ReadingTheme`、以及静态相对时间格式化函数 `formatSessionTime(_:)`。 |
| `ACPClient.swift` | 与 `/Users/callum/.local/bin/agy acp` 的 JSON-RPC 2.0 stdio 通信层。已接入：`initialize`、`authenticate`、`auth/logout`、`session/new`（支持 `additionalDirectories` 与 `_meta.antigravity.systemPrompt.append`）、`session/load`、`session/close`、`session/list`、`session/prompt`（支持文本、Base64 图片、`embeddedContext` 的 `resource`/`resource_link`）、`session/cancel`、`session/set_config_option`、`session/set_mode`、`session/request_permission`、`fs/read_text_file`、`fs/write_text_file`；支持 `plan`、`tool_call`/`tool_call_update`（含 `rawInput`/`rawOutput`/`diff`/`locations`）、`agent_thought_chunk`、`usage_update` 等事件解析；`.prompt(sessionId)` 绑定了会话 ID。 |
| `AppViewModel.swift` | 全局状态机与业务逻辑中心：按 `sessionId` 隔离维护多会话并发状态（`runningSessionIds`、`cachedMessagesBySession`、`cachedPlansBySession`、`queuedMessagesBySession`、`turnStartTimesBySession`）；管理 `/` 斜杠命令、`@` 工作区文件模糊补全、权限回车批准/Esc 取消、多图/文件拖拽粘贴、运行中排队与二次回车立即发送、单轮计时持久化、macOS 完成通知、独立临时 `/btw` 旁路会话管理。 |
| `ContentView.swift` | 主窗口布局：全铺贴边分栏、`NSVisualEffectView(.sidebar, .behindWindow)` 透壁纸侧边栏、可拖拽持久化宽度的 1px/8pt 分界线（`200~440pt`，双击重置 `260pt`）、Arc 风格左边缘悬停浮现 Liquid Glass 侧边栏（`SidebarPeekState`）、`detailView` 主画布、顶部浮层 banners、底部悬浮组件栈（`@` 补全、`/` 命令、`PlanChecklistView`、排队卡片、权限卡片、Liquid Glass 输入框）、右侧 `/btw` 抽屉、全窗口图片 Lightbox 预览。 |
| `ChatWebView.swift` | **当前待重构组件**：封装 `WKWebView` 与 `antigravlocal://` 本地图协议；已实现 `SyncFingerprint` 脏检查、`window.patchLastMessage` 流式单消息增量 IPC，以及点击图片路由至原生 Lightbox。 |
| `Resources/chat.html` | **当前待替换的 Web 渲染层**：负责 Markdown（marked）、LaTeX（KaTeX）、Mermaid、代码 Diff 卡片、代码块语言栏与复制、左侧 5px 对话轮次导航点（`#turnRail`）、滚动回到底部按钮。 |
| `ComposerTextView.swift` | 基于 `NSTextView` 的原生多行输入框（`SmartComposerNSTextView`）：支持 Enter 发送 / Shift+Enter 换行、粘贴图片、拖拽文件/图片；原生 `draw(_:)` 在 `string.isEmpty && !hasMarkedText()` 时绘制占位符，彻底规避中文拼音输入法预编辑重叠。 |
| `BtwDrawerView.swift` | 右侧 `/btw` 旁路对话抽屉 UI（`350pt` 宽）：独立临时 ACP 会话，自动携带主对话近期上下文摘要，不污染主会话与左侧历史列表。 |
| `PlanChecklistView.swift` | 实时渲染 ACP `plan` 更新的 Liquid Glass 折叠任务清单卡片。 |
| `QuickSwitcherView.swift` | `⌘K` 全局快速切换浮层（模糊搜索历史会话与常用操作）。 |
| `SettingsView.swift` | `⌘,` 原生分组表单设置窗口（外观与通知 / 工作区与提示词 / 账号与更新）。 |
| `UpdateManager.swift` | 通过 `github.com/releases/latest` HEAD 重定向绕开 API 限流的自更新管理器，支持后台下载 DMG、挂载、替换并重启。 |

---

## 4. 对话中已明确的用户需求与设计偏好（务必保持）

以下是用户在多轮迭代中明确定型并验收的设计要求，**重构时不可回退**：

1. **窗口与分栏外观**：
   - **不要**悬浮圆角卡片主画布，保持 macOS 27 默认**全铺贴边分栏**。
   - **侧边栏必须保留透壁纸的液态玻璃质感**（`NSVisualEffectView` `.sidebar` + `.behindWindow`），不能被不透明纯色遮挡。
   - 侧边栏分界线支持**手动拖拽调宽**（`200~440pt` 持久化记忆、原生左右缩放光标、双击重置）。
   - **Arc 风格自动浮现侧边栏**：当侧边栏隐藏时，鼠标移至窗口左边缘自动滑出 Liquid Glass 悬浮侧边栏，移回对话区自动平滑收回，点击图钉或 `⌘S` 固定。
2. **侧边栏按钮与列表规范**：
   - 顶部「打开工作区目录」与「隐藏侧边栏」按钮放在与交通灯同轴的一行，采用 macOS 27 交互式 Liquid Glass 胶囊组合；搜索框通栏；工作区分组右侧 `+` 按钮**无常驻灰底框**且位置固定不跳动。
   - **当前选中会话**：无蓝点、无「当前」标签、无蓝底，使用**中性浅灰底**。
   - **正在运行会话**：前方固定 `14pt` 槽位显示无色迷你转圈（**标题不要缩进**，后面**不要**「运行中」彩色标签）。
   - **会话时间**：必须使用**静态相对时间**（`刚刚` / `X 分钟前` / `HH:mm` / `昨天` / `M月d日`），禁止使用会逐秒跳动的 `Text(dt, style: .relative)`。
   - **多会话并发运行**：切换或新建会话时，后台正在运行的会话**绝不能停止**，切回时直接从内存恢复实时流。
3. **输入与交互习惯**：
   - **字体系统统一**：侧边栏分组 `12pt Semibold` / 会话标题 `13pt` / 时间 `11pt` / 标题栏 `13.5pt Semibold` / 底部胶囊 `12pt Medium`；**输入框字号必须与对话正文字号联动**（`13~18pt`），不能写死小字号。
   - **中文输入法兼容**：拼音输入预编辑态不得与占位符重叠。
   - **排队指令**：AI 运行中发送消息默认加入待发队列；输入框为空且队列已有指令时，**再次回车立即打断并发送**。
4. **对话内容展示**：
   - **思考过程**：受「显示 AI 思考过程」总开关控制（设置窗 & 显示菜单），开启时展开必须**完整显示全文（不限高截断）**，关闭时完全隐藏。
   - **工具调用**：运行中自动将已完成的工具调用折叠为 1 行摘要，仅展开当前运行项，避免 `File ../../...` 刷屏；完成后收起，点开可看 Diff、文件位置、入参和输出。
   - **右侧 `/btw` 旁路对话**：输入 `/btw`、`/btw 问题` 或按 `⌘B` 打开右侧抽屉，不影响主会话。
   - **左侧轮次导航点**：精简的 `5px` 纵向圆点，悬停预览提问摘要，点击平滑跳转。
   - **系统菜单与右上角**：主画布右上角保持干净留空；4 套主题（跟随系统/浅色/深色/护眼）与字号调节保留。

---

## 5. 即将开展的下一阶段需求（待实现）

用户已明确提出以下两大后续目标（**当前尚未动代码，等待下一位 Agent 实施**）：

### 目标一：彻底去除 WebKit，将聊天消息流重构为 100% macOS 原生实现
- **动机**：用户希望彻底告别浏览器控件（`WKWebView` / `chat.html`），实现纯粹的 macOS 原生应用体验与极致内存/滚动性能。
- **需要覆盖的能力**：
  1. 原生消息流视图（SwiftUI `ScrollView` + `LazyVStack` 或 AppKit `NSTableView`/`NSCollectionView` + `NSTextView`），支持右对齐用户气泡、左对齐全宽助手流式输出、无卡顿增量更新与精准自动滚底。
  2. 原生 Markdown 渲染（标题、列表、引用、表格、行内代码、链接点击打开本地文件/网页）、代码块高亮与语言标题栏+一键复制按钮。
  3. 思考过程折叠区、可展开富工具调用卡片（Diff 红绿对比视图、文件定位 Chip、输入输出）、消息图片缩略图与点击全窗口 Lightbox 预览、tokcost 统计胶囊、底部「重新生成」「复制 Markdown」操作。
  4. **数学公式与 Mermaid 图表的处理策略**：macOS 原生无内置 KaTeX / Mermaid 引擎；需评估并选择合适方案（例如 Swift 原生公式渲染库或 `NSAttributedString` 排版，Mermaid 若无纯原生库可考虑精简 SVG 渲染或按需处理——注意向用户说明纯原生下的能力边界）。
  5. 左侧 5px 轮次导航点（Turn Dot Navigator）与「↓ 回到底部」悬浮玻璃按钮同步迁移至原生实现。
  6. 确保跨段落或单条消息内的文本可流畅选中复制（`.textSelection(.enabled)` 或 `NSTextView`）。

### 目标二：接入工作区文档预览与轻编辑面板
- **动机**：用户在工作区完成文档编辑（如 `.md`、`.docx`、`.pptx`、`.xlsx`、`.pdf`、代码文件等）后，希望无需打开外部软件即可直接在 Antigrav 内预览（并支持轻编辑）。
- **推荐原生技术方案（纯 macOS 系统框架，零额外依赖）**：
  1. **通用办公与富媒体文档（`.docx` / `.pptx` / `.xlsx` / `.pages` / `.key` / `.pdf` / 图片）**：使用苹果原生 **`QuickLookUI`（`QLPreviewView`）** 与 **`PDFKit`（`PDFView`）**，实现原汁原味的翻页、缩放与排版预览；右上角可配「在访达中显示 / 用默认应用打开」按钮。
  2. **Markdown（`.md`）与源码/文本文件（`.swift` / `.py` / `.ts` / `.json` 等）**：使用原生 **`NSTextView`** 轻编辑器，支持源码编辑、`⌘S` 保存、`Live Preview`（针对 `.md` 提供源码/预览/分栏切换）。
  3. **入口与交互**：
     - 在右侧面板区域设计工作区文件浏览器 / 文档预览面板（可与 `/btw` 抽屉通过分段切换或独立标签共存）。
     - 点击聊天消息中的文件链接、工具调用里的文件路径 Chip，或从工作区目录树点击文件时，直接在该面板打开预览。

---

## 6. 接手 Agent 操作建议

1. 开始修改前，建议先运行 `swift build` 确认当前 `v0.3.5` 基线可正常编译（注意若在沙盒环境运行，`swift build` 可能需要 `BypassSandbox: true`）。
2. 任何 UI 状态属性严禁使用 `@State`，统一用 `@StateObject` + `ObservableObject` 或放入 `AppViewModel`。
3. 完成后使用 `bash ./release.sh v0.4.0`（或对应版本号）在本地签名打包发布，并同步更新 `.project-memory/` 记忆。
