import AppKit
import SwiftUI

final class SmartComposerNSTextView: NSTextView {
    var placeholderText: String = "" {
        didSet { needsDisplay = true }
    }
    var isDarkAppearance: Bool = false {
        didSet {
            if oldValue != isDarkAppearance {
                needsDisplay = true
            }
        }
    }
    var onSubmit: (() -> Void)?
    var onPasteImage: (() -> Bool)?
    var onDropImageURLs: (([URL]) -> Bool)?
    var onDropNSImage: ((NSImage) -> Bool)?

    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "bmp", "heic", "heif", "tif", "tiff",
    ]

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        needsDisplay = true
    }

    override func unmarkText() {
        super.unmarkText()
        needsDisplay = true
    }

    override func didChangeText() {
        super.didChangeText()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        // Only draw placeholder when truly empty AND not composing IME (Pinyin / Japanese / etc.)
        if string.isEmpty && !hasMarkedText() && !placeholderText.isEmpty {
            let inset = textContainerInset
            let pad = textContainer?.lineFragmentPadding ?? 5
            let rect = NSRect(
                x: inset.width + pad,
                y: inset.height,
                width: max(0, bounds.width - (inset.width + pad) * 2),
                height: max(0, bounds.height - inset.height * 2)
            )
            let style = NSMutableParagraphStyle()
            style.lineBreakMode = .byTruncatingTail
            style.lineHeightMultiple = 1.32
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: 14.5),
                .foregroundColor: isDarkAppearance
                    ? NSColor.white.withAlphaComponent(0.38)
                    : NSColor.black.withAlphaComponent(0.34),
                .paragraphStyle: style,
            ]
            (placeholderText as NSString).draw(in: rect, withAttributes: attrs)
        }
    }

    override func keyDown(with event: NSEvent) {
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        let mods = event.modifierFlags.intersection([.shift, .command, .option, .control])
        if isReturn && mods.isEmpty && !hasMarkedText() {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        if let onPasteImage, onPasteImage() {
            return
        }
        super.paste(sender)
    }

    private func extractDraggedFileURLs(_ sender: NSDraggingInfo) -> [URL] {
        let pb = sender.draggingPasteboard
        var results: [URL] = []
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true
        ]) as? [URL] {
            results.append(contentsOf: urls)
        }
        if results.isEmpty, let items = pb.pasteboardItems {
            for item in items {
                if let str = item.string(forType: .fileURL), let u = URL(string: str), u.isFileURL {
                    results.append(u)
                }
            }
        }
        return results
    }

    private func hasDraggedFileOrImage(_ sender: NSDraggingInfo) -> Bool {
        if !extractDraggedFileURLs(sender).isEmpty { return true }
        let pb = sender.draggingPasteboard
        return NSImage.canInit(with: pb)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasDraggedFileOrImage(sender) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if hasDraggedFileOrImage(sender) {
            return .copy
        }
        return super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let fileURLs = extractDraggedFileURLs(sender)
        if !fileURLs.isEmpty, let onDropImageURLs, onDropImageURLs(fileURLs) {
            return true
        }
        if let img = NSImage(pasteboard: sender.draggingPasteboard),
           let onDropNSImage, onDropNSImage(img) {
            return true
        }
        return super.performDragOperation(sender)
    }
}

struct ComposerTextView: NSViewRepresentable {
    @Environment(\.colorScheme) private var colorScheme
    @Binding var text: String
    var placeholder: String
    var fontSize: CGFloat = 14.5
    var onSubmit: () -> Void
    var onPasteImage: () -> Bool
    var onDropImageURLs: ([URL]) -> Bool
    var onDropNSImage: (NSImage) -> Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    private func resolvedTextColor(isDark: Bool) -> NSColor {
        isDark ? NSColor(white: 0.94, alpha: 1.0) : NSColor(white: 0.11, alpha: 1.0)
    }

    private func makeTypingAttributes(isDark: Bool) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = 1.32
        return [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: resolvedTextColor(isDark: isDark),
            .paragraphStyle: style,
        ]
    }

    func makeNSView(context: Context) -> NSScrollView {
        let isDark = (colorScheme == .dark)
        let app = NSAppearance(named: isDark ? .darkAqua : .aqua)

        let scroll = NSScrollView()
        scroll.appearance = app
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder

        let tv = SmartComposerNSTextView()
        tv.appearance = app
        tv.isDarkAppearance = isDark
        tv.isRichText = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.font = NSFont.systemFont(ofSize: fontSize)
        tv.typingAttributes = makeTypingAttributes(isDark: isDark)
        tv.placeholderText = placeholder
        tv.textColor = resolvedTextColor(isDark: isDark)
        tv.insertionPointColor = .controlAccentColor
        tv.textContainerInset = NSSize(width: 2, height: 4)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.registerForDraggedTypes([.fileURL, .tiff, .png])
        tv.delegate = context.coordinator
        tv.onSubmit = onSubmit
        tv.onPasteImage = onPasteImage
        tv.onDropImageURLs = onDropImageURLs
        tv.onDropNSImage = onDropNSImage

        scroll.documentView = tv
        context.coordinator.textView = tv
        return scroll
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let tv = scrollView.documentView as? SmartComposerNSTextView else { return }
        let isDark = (colorScheme == .dark)
        let app = NSAppearance(named: isDark ? .darkAqua : .aqua)
        if scrollView.appearance?.name != app?.name {
            scrollView.appearance = app
            tv.appearance = app
        }
        if tv.isDarkAppearance != isDark {
            tv.isDarkAppearance = isDark
            tv.textColor = resolvedTextColor(isDark: isDark)
            tv.typingAttributes = makeTypingAttributes(isDark: isDark)
            if !tv.string.isEmpty {
                let len = (tv.string as NSString).length
                tv.textStorage?.addAttribute(.foregroundColor, value: resolvedTextColor(isDark: isDark), range: NSRange(location: 0, length: len))
            }
        }
        tv.onSubmit = onSubmit
        tv.onPasteImage = onPasteImage
        tv.onDropImageURLs = onDropImageURLs
        tv.onDropNSImage = onDropNSImage
        if tv.placeholderText != placeholder {
            tv.placeholderText = placeholder
        }
        if tv.font?.pointSize != fontSize {
            tv.font = NSFont.systemFont(ofSize: fontSize)
            tv.typingAttributes = makeTypingAttributes(isDark: isDark)
            tv.needsDisplay = true
        }
        if tv.string != text && !tv.hasMarkedText() {
            tv.string = text
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ComposerTextView
        weak var textView: SmartComposerNSTextView?

        init(_ parent: ComposerTextView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if parent.text != tv.string {
                parent.text = tv.string
            }
        }
    }
}
