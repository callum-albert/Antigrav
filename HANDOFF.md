# Antigrav 项目交接文档（Agent Handoff）

> **当前版本**：`v0.4.4`（GitHub Repo：`git@github.com:callum-albert/Antigrav.git`）  
> **本地源码目录**：`/Users/callum/Documents/my_project/Antigrav`  
> **当前状态**：已完成 `v0.4.4` 发布；消息流已稳定回退至 `v0.3.5` 高性能增量渲染 WebKit 方案，并已完整集成左侧「对话 | 文件」文件树、右侧全高文档预览/轻编辑面板、左右双侧边栏可拖拽调宽、深色模式输入框修复、会话删除容错与全新彩虹 A 超椭圆图标。

---

## 1. 项目简介与不可违背的底线

### 1.1 项目定位
**Antigrav** 是一款基于 **Apple macOS 27 原生设计语言（SwiftUI + AppKit + Liquid Glass）** 打造的超轻量桌面客户端（打包后 DMG 约 **2.8 MB**），作为官方 `agy` CLI（Antigravity ACP Server）的图形界面壳子。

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
3. **AppKit `NSTextView` 深浅色同步陷阱**：
   - 当应用内强制切换主题（`.dark` / `.light` / `.warm`）与 macOS 系统外观不一致时，AppKit 控件（如 `ComposerTextView`）不会自动跟随 SwiftUI `.preferredColorScheme`。必须在 `makeNSView` / `updateNSView` 中通过 `@Environment(\.colorScheme)` 显式设置 `NSAppearance` 与文本/占位符颜色，防止出现文字反色或看不清的问题。
4. **Codesign 扩展属性陷阱**：
   - 项目目录位于 `~/Documents` 下，受 macOS FileProvider / iCloud 扩展属性影响，直接在 `dist/` 组装 `.app` 会导致 `codesign` 报 `resource fork, Finder information, or similar detritus not allowed`。
   - `build_dmg.sh` 已修复为在 `/tmp/antigrav-pkg.XXXXXX` 中组装与签名，再输出 DMG 到 `dist/Antigrav.dmg`。

---

## 3. 当前代码架构（`Sources/Antigrav/`）

| 文件 | 核心职责 |
| :--- | :--- |
| `AntigravApp.swift` | 应用入口、`@NSApplicationDelegateAdaptor`、`WindowGroup`（`.hiddenTitleBar`）、系统菜单栏命令（新建、`⌘K` 快速切换、`⌘S` 仅在文档有未保存修改时保存否则切换侧边栏、`⌘B` `/btw`、主题/字号/思考开关、导出 Markdown `⇧⌘E`）与原生 `Settings` 窗口（`⌘,`）。 |
| `Models.swift` | 核心数据模型：`SessionSummary`、`AuthMethodInfo`、`PlanEntry`、`ConfigOption`、`ModeInfo`、`SlashCommandInfo`、`WorkspaceFileCandidate`、`PendingPermission`、`ToolDiff`、`ToolLocation`、`ToolActivity`、`ChatMessage`、`ReadingTheme`、`SidebarTab`（对话/文件），以及静态相对时间格式化函数 `formatSessionTime(_:)`。 |
| `ACPClient.swift` | 与 `/Users/callum/.local/bin/agy acp` 的 JSON-RPC 2.0 stdio 通信层。已接入：`initialize`、`authenticate`、`auth/logout`、`session/new`（支持 `additionalDirectories` 与 `_meta.antigravity.systemPrompt.append`）、`session/load`、`session/close`、`session/list`、`session/prompt`（支持文本、Base64 图片、`embeddedContext` 的 `resource`/`resource_link`）、`session/cancel`、`session/set_config_option`、`session/set_mode`、`session/request_permission`、`fs/read_text_file`、`fs/write_text_file`；支持 `plan`、`tool_call`/`tool_call_update`（含 `rawInput`/`rawOutput`/`diff`/`locations`）、`agent_thought_chunk`、`usage_update` 等事件解析；`.prompt(sessionId)` 绑定了会话 ID。 |
| `AppViewModel.swift` | 全局状态机与业务逻辑中心：按 `sessionId` 隔离维护多会话并发状态（`runningSessionIds`、`cachedMessagesBySession`、`cachedPlansBySession`、`queuedMessagesBySession`、`turnStartTimesBySession`）；管理 `/` 斜杠命令、`@` 工作区文件模糊补全、权限回车批准/Esc 取消、多图/文件拖拽粘贴、运行中排队与二次回车立即发送、单轮计时持久化、macOS 完成通知、独立临时 `/btw` 旁路会话、`DocumentStore` 文档状态、以及 `deleteSession`（对 `conversation not found` 容错清理）。 |
| `ContentView.swift` | 主窗口布局：全铺贴边分栏、`NSVisualEffectView(.sidebar, .behindWindow)` 透壁纸左侧边栏（顶部「对话 \| 文件」分段胶囊切换共用搜索框）、左右双侧边栏可拖拽持久化宽度分界线（左侧 `200~440pt` / 右侧 `280~760pt`，均支持双击重置）、Arc 风格左边缘悬停浮现 Liquid Glass 侧边栏（`SidebarPeekState`）、`detailView` 主画布、顶部浮层 banners、底部悬浮组件栈（`@` 补全、`/` 命令、`PlanChecklistView`、排队卡片、权限卡片、Liquid Glass 输入框）、右侧全高文档预览/编辑器（`WorkspacePanel`）与 `/btw` 抽屉（`BtwDrawerView`）互斥占位、全窗口图片 Lightbox 预览。 |
| `WorkspacePanel.swift` | 工作区文档与预览模块：提供 `DocumentStore`（文本读/写/脏检查/外部改动冲突检测）、左侧边栏专用的 `WorkspaceFileTreeView`（过滤 `.git`/`node_modules`/`.build`/`DerivedData` 等并支持文件搜索），以及右侧全高 `WorkspacePanel`（`.md` 源码/预览/分栏编辑与 `MarkdownPreviewPane`、代码文本轻编辑保存、`PDFKit` 预览、`QuickLookUI` 原生预览 `.docx`/`.pptx`/`.xlsx` 等）。 |
| `ChatWebView.swift` | 增量渲染消息流组件：封装 `WKWebView` 与 `antigravlocal://` 本地图协议；实现 `SyncFingerprint` 脏检查、`window.patchLastMessage` 流式单消息增量 IPC、点击图片路由至原生 Lightbox，以及点击本地文件路径回调至 `WorkspacePanel` 打开预览。 |
| `Resources/chat.html` | 消息流渲染层：按消息 ID 键控 DOM 复用 + `requestAnimationFrame` 合帧；支持 Markdown（marked）、LaTeX（KaTeX）、Mermaid、可展开富工具调用卡片（Diff 视图/文件位置标签）、运行中已完成工具自动折叠、思考过程全文展开/隐藏开关、代码块语言栏与复制、左侧 5px 对话轮次导航点（`#turnRail`）、滚动回到底部按钮。 |
| `ComposerTextView.swift` | 基于 `NSTextView` 的原生多行输入框（`SmartComposerNSTextView`）：支持 Enter 发送 / Shift+Enter 换行、粘贴图片、拖拽文件/图片；显式同步深浅色 `NSAppearance` 与文本/占位符对比色；原生 `draw(_:)` 在 `string.isEmpty && !hasMarkedText()` 时绘制占位符，彻底规避中文拼音输入法预编辑重叠。 |
| `BtwDrawerView.swift` | 右侧 `/btw` 旁路对话抽屉 UI：独立临时 ACP 会话，自动携带主对话近期上下文摘要，不污染主会话与左侧历史列表。 |
| `PlanChecklistView.swift` | 实时渲染 ACP `plan` 更新的 Liquid Glass 折叠任务清单卡片。 |
| `QuickSwitcherView.swift` | `⌘K` 全局快速切换浮层（模糊搜索历史会话与常用操作）。 |
| `SettingsView.swift` | `⌘,` 原生分组表单设置窗口（外观与通知 / 工作区与提示词 / 账号与更新）。 |
| `UpdateManager.swift` | 通过 `github.com/releases/latest` HEAD 重定向绕开 API 限流的自更新管理器，支持后台下载 DMG、挂载、替换并重启。 |
| `Resources/AppIconSource.png` | 1024x1024 原生彩虹 A 图标源文件；`build_dmg.sh` 构建时按标准 macOS 超椭圆裁切生成全尺寸 `.icns`。 |

---

## 4. 已定型的用户需求与设计偏好（后续迭代务必保持）

1. **窗口与分栏布局**：
   - 保持 macOS 27 默认**全铺贴边分栏**（不要悬浮圆角画布），侧边栏保留透壁纸液态玻璃质感（`NSVisualEffectView` `.sidebar` + `.behindWindow`）。
   - **左右双侧边栏均可拖拽调宽**（左侧 `200~440pt`，右侧 `280~760pt`），持久化记忆并支持双击重置。
   - **Arc 风格自动浮现侧边栏**：隐藏左侧边栏时，鼠标移至左边缘自动滑出 Liquid Glass 悬浮侧边栏，移回对话区自动平滑收回。
   - **工作区文件树在左侧，右侧专注预览**：左侧边栏顶部通过「对话 | 文件」胶囊切换会话列表与工作区文件树，右侧边栏 100% 全高专门用于预览和轻编辑文档（或切换 `/btw`）。
2. **侧边栏列表与交互规范**：
   - 顶部工具按钮与交通灯同轴对齐；工作区分组 `+` 按钮无常驻灰底框；当前选中会话使用**中性浅灰底**（无蓝点、无「当前」标签）。
   - 正在运行会话仅在前方固定 `14pt` 槽位显示无色迷你转圈（标题零缩进、无「运行中」彩色标签），支持多会话并发运行不中断。
   - 会话时间使用静态相对时间（`刚刚` / `X 分钟前` / `HH:mm` / `昨天` / `M月d日`）。
3. **输入、字体与对话渲染**：
   - 输入框字号跟随正文字号联动（`13~18pt`），显式适配深色/浅色主题对比度，且兼容中文 IME 组合态无占位符重叠。
   - 运行中插入指令再次回车立即打断发送；思考过程受总开关控制，展开即显示全文；消息流坚持当前高性能增量渲染 WKWebView（保留 KaTeX / Mermaid / Diff / 5px 轮次导航点）。

---

## 5. 接手 Agent 操作建议

1. 每次修改代码后，务必在 `/Users/callum/Documents/my_project/Antigrav` 运行 `swift build` 验证无编译错误。
2. 严禁在 SwiftUI `View` 中使用 `@State` 或 `@AppStorage`（macOS 27.2 CLT 缺宏插件）；所有新建的 `AppKit` `NSViewRepresentable` 控件注意同步 `NSAppearance` 以兼容深浅色切换。
3. 发版统一使用 `bash ./release.sh vX.Y.Z` 完成打包、`"Antigrav Local Dev"` 证书签名与 GitHub Release 上传，并同步更新 `.project-memory/`。
