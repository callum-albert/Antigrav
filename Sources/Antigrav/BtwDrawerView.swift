import AppKit
import SwiftUI

struct BtwDrawerView: View {
    @ObservedObject var vm: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            // Native titlebar-aligned header
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text("/btw 旁路对话")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if !vm.btwMessages.isEmpty {
                    Button {
                        vm.resetBtwSession()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .help("清空本次 /btw 对话")
                }
                Button {
                    vm.closeBtwDrawer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("关闭右侧边栏 (⌘B)")
            }
            .frame(height: 38)
            .padding(.horizontal, 14)

            Divider().opacity(0.45)

            // Message list
            if vm.btwMessages.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "sparkles")
                        .font(.system(size: 22))
                        .foregroundStyle(.tertiary)
                    Text("随时插问，不污染主会话")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("自动携带当前主对话上下文摘要\n主会话运行中也可并发提问")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            ForEach(vm.btwMessages) { msg in
                                btwBubble(msg)
                                    .id(msg.id)
                            }
                        }
                        .padding(14)
                    }
                    .onChange(of: vm.btwMessages.last?.markdown) { _, _ in
                        if let lastId = vm.btwMessages.last?.id {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                    .onChange(of: vm.btwMessages.count) { _, _ in
                        if let lastId = vm.btwMessages.last?.id {
                            proxy.scrollTo(lastId, anchor: .bottom)
                        }
                    }
                }
            }

            Divider().opacity(0.4)

            // Compact Liquid Glass composer
            HStack(alignment: .bottom, spacing: 8) {
                ComposerTextView(
                    text: $vm.btwDraft,
                    placeholder: "顺便问一句 (Enter 发送)…",
                    fontSize: 13.5,
                    onSubmit: { vm.sendBtwMessage() },
                    onPasteImage: { false },
                    onDropImageURLs: { _ in false },
                    onDropNSImage: { _ in false }
                )
                .frame(minHeight: 24, maxHeight: 72)

                if vm.btwIsGenerating {
                    Button {
                        vm.cancelBtwGeneration()
                    } label: {
                        Image(systemName: "stop.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help("停止生成")
                } else {
                    let canSend = vm.isConnected && !vm.btwDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button {
                        vm.sendBtwMessage()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(canSend ? Color.accentColor : Color.secondary.opacity(0.4))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .help("发送 (Enter)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .liquidGlassSurface(cornerRadius: 14)
            .padding(10)
        }
    }

    @ViewBuilder
    private func btwBubble(_ msg: ChatMessage) -> some View {
        if msg.role == "user" {
            HStack {
                Spacer(minLength: 24)
                Text(msg.markdown)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 7)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(msg.modelName ?? "Antigravity")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    Spacer()
                    if !msg.markdown.isEmpty {
                        Button {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(msg.markdown, forType: .string)
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("复制回复")
                    }
                }
                if msg.markdown.isEmpty && vm.btwIsGenerating {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).scaleEffect(0.75)
                        Text("思考中…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(LocalizedStringKey(msg.markdown))
                        .font(.system(size: 13))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 4)
        }
    }
}
