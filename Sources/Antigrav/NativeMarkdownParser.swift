import Foundation
import Markdown

// MARK: - AST Block & Inline Models

enum TableColumnAlignment: Equatable {
    case left, center, right, none
}

struct InlineStyle: Equatable, Hashable {
    var isBold: Bool = false
    var isItalic: Bool = false
    var isStrikethrough: Bool = false
    var isCode: Bool = false
    var linkURL: URL? = nil
}

enum InlineRun: Equatable {
    case text(String, style: InlineStyle)
    case math(String)
    case image(source: String, alt: String)
    case lineBreak
}

struct ListItemBlock: Identifiable, Equatable {
    let id: String
    let checkbox: Bool? // nil = normal item, true = checked, false = unchecked
    let blocks: [NativeMarkdownBlock]
}

enum NativeMarkdownBlock: Identifiable, Equatable {
    case heading(id: String, level: Int, runs: [InlineRun])
    case paragraph(id: String, runs: [InlineRun])
    case codeBlock(id: String, language: String, code: String)
    case mathBlock(id: String, latex: String)
    case mermaid(id: String, code: String)
    case table(id: String, alignments: [TableColumnAlignment], headers: [[InlineRun]], rows: [[[InlineRun]]])
    case blockquote(id: String, blocks: [NativeMarkdownBlock])
    case list(id: String, ordered: Bool, startIndex: Int, items: [ListItemBlock])
    case image(id: String, source: String, alt: String)
    case thematicBreak(id: String)

    var id: String {
        switch self {
        case .heading(let id, _, _),
             .paragraph(let id, _),
             .codeBlock(let id, _, _),
             .mathBlock(let id, _),
             .mermaid(let id, _),
             .table(let id, _, _, _),
             .blockquote(let id, _),
             .list(let id, _, _, _),
             .image(let id, _, _),
             .thematicBreak(let id):
            return id
        }
    }
}

struct ParsedMarkdownResult: Equatable {
    let blocks: [NativeMarkdownBlock]
    let lastTokcostLine: String?
}

// MARK: - Incremental & Memoized Parser Cache

@MainActor
final class MarkdownBlockCache {
    static let shared = MarkdownBlockCache()

    private struct Entry {
        let hash: Int
        let result: ParsedMarkdownResult
    }

    private var completedCache: [String: Entry] = [:]
    private let maxEntries = 300

    func parse(messageId: String, rawMarkdown: String, isStreaming: Bool) -> ParsedMarkdownResult {
        let hash = rawMarkdown.hashValue
        if !isStreaming, let cached = completedCache[messageId], cached.hash == hash {
            return cached.result
        }

        let result = NativeMarkdownParser.parse(rawMarkdown, idPrefix: messageId)

        if !isStreaming {
            if completedCache.count >= maxEntries {
                completedCache.removeAll(keepingCapacity: true)
            }
            completedCache[messageId] = Entry(hash: hash, result: result)
        }
        return result
    }
}

// MARK: - Parser Implementation

enum NativeMarkdownParser {
    private static let tokcostRegex = try! NSRegularExpression(
        pattern: #"^[ \t>*-]*(?:⚠️?|△|▲)?[ \t]*((?:🟢|🔴|🟡)[ \t]*上下文大小[^\n]*)$"#,
        options: [.anchorsMatchLines]
    )

    static func parse(_ rawMarkdown: String, idPrefix: String) -> ParsedMarkdownResult {
        let (cleanedMd, lastTokcost) = extractTokcostLines(rawMarkdown)
        guard !cleanedMd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ParsedMarkdownResult(blocks: [], lastTokcostLine: lastTokcost)
        }

        // Protect block math ($$...$$ and \[...\]) outside fenced code blocks
        // so cmark-gfm doesn't strip backslashes or underscores.
        let (preprocessed, mathPlaceholders) = extractBlockMathPlaceholders(cleanedMd)

        let document = Document(parsing: preprocessed, options: [.parseBlockDirectives])
        var visitor = BlockConverter(idPrefix: idPrefix, mathPlaceholders: mathPlaceholders)
        let blocks = visitor.convert(document.children)
        return ParsedMarkdownResult(blocks: blocks, lastTokcostLine: lastTokcost)
    }

    private static func extractTokcostLines(_ raw: String) -> (String, String?) {
        let ns = raw as NSString
        let matches = tokcostRegex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return (raw, nil) }

        var lastLine: String?
        let mutable = NSMutableString(string: raw)
        for match in matches.reversed() {
            if match.numberOfRanges > 1 {
                let captured = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if lastLine == nil { lastLine = captured }
            }
            mutable.replaceCharacters(in: match.range, with: "")
        }
        let trimmed = (mutable as String).replacingOccurrences(
            of: #"\s+$"#,
            with: "",
            options: .regularExpression
        )
        return (trimmed, lastLine)
    }

    private static func extractBlockMathPlaceholders(_ input: String) -> (String, [String: String]) {
        let lines = input.components(separatedBy: "\n")
        var output: [String] = []
        var placeholders: [String: String] = [:]
        var inFence = false
        var fenceChar: Character = "`"
        var fenceCount = 0

        var i = 0
        var mathCounter = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Track fenced code blocks
            if let first = trimmed.first, (first == "`" || first == "~") {
                let count = trimmed.prefix(while: { $0 == first }).count
                if count >= 3 {
                    if !inFence {
                        inFence = true
                        fenceChar = first
                        fenceCount = count
                    } else if first == fenceChar && count >= fenceCount && trimmed.dropFirst(count).trimmingCharacters(in: .whitespaces).isEmpty {
                        inFence = false
                    }
                    output.append(line)
                    i += 1
                    continue
                }
            }

            if inFence {
                output.append(line)
                i += 1
                continue
            }

            // Single-line $$ ... $$ or \[ ... \]
            if trimmed.hasPrefix("$$") && trimmed.hasSuffix("$$") && trimmed.count > 4 {
                let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                let token = "ANTIGRAVMATHBLOCK\(mathCounter)END"
                mathCounter += 1
                placeholders[token] = inner
                output.append("\n\(token)\n")
                i += 1
                continue
            }
            if trimmed.hasPrefix("\\[") && trimmed.hasSuffix("\\]") && trimmed.count > 4 {
                let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespacesAndNewlines)
                let token = "ANTIGRAVMATHBLOCK\(mathCounter)END"
                mathCounter += 1
                placeholders[token] = inner
                output.append("\n\(token)\n")
                i += 1
                continue
            }

            // Multi-line $$ ... $$ or \[ ... \]
            let isDollarStart = trimmed == "$$" || (trimmed.hasPrefix("$$") && !trimmed.dropFirst(2).contains("$$"))
            let isBracketStart = trimmed == "\\[" || (trimmed.hasPrefix("\\[") && !trimmed.contains("\\]"))

            if isDollarStart || isBracketStart {
                let endDelim = isDollarStart ? "$$" : "\\]"
                var collected: [String] = []
                let firstContent = isDollarStart
                    ? String(trimmed.dropFirst(2))
                    : String(trimmed.dropFirst(2))
                if !firstContent.trimmingCharacters(in: .whitespaces).isEmpty {
                    collected.append(firstContent)
                }

                var j = i + 1
                var foundEnd = false
                while j < lines.count {
                    let nextLine = lines[j]
                    let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                    if nextTrimmed == endDelim || nextTrimmed.hasSuffix(endDelim) {
                        let beforeEnd = nextTrimmed == endDelim
                            ? ""
                            : String(nextTrimmed.dropLast(endDelim.count))
                        if !beforeEnd.trimmingCharacters(in: .whitespaces).isEmpty {
                            collected.append(beforeEnd)
                        }
                        foundEnd = true
                        break
                    }
                    collected.append(nextLine)
                    j += 1
                }

                if foundEnd {
                    let latex = collected.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    let token = "ANTIGRAVMATHBLOCK\(mathCounter)END"
                    mathCounter += 1
                    placeholders[token] = latex
                    output.append("\n\(token)\n")
                    i = j + 1
                    continue
                }
            }

            output.append(line)
            i += 1
        }

        return (output.joined(separator: "\n"), placeholders)
    }
}

// MARK: - AST Visitor

private struct BlockConverter {
    let idPrefix: String
    let mathPlaceholders: [String: String]
    private var counter = 0

    init(idPrefix: String, mathPlaceholders: [String: String]) {
        self.idPrefix = idPrefix
        self.mathPlaceholders = mathPlaceholders
    }

    private mutating func nextId(_ kind: String) -> String {
        let idx = counter
        counter += 1
        return "\(idPrefix)-\(kind)-\(idx)"
    }

    mutating func convert(_ markup: MarkupChildren) -> [NativeMarkdownBlock] {
        var result: [NativeMarkdownBlock] = []
        for child in markup {
            if let block = convertSingle(child) {
                result.append(block)
            }
        }
        return result
    }

    private mutating func convertSingle(_ node: Markup) -> NativeMarkdownBlock? {
        switch node {
        case let heading as Heading:
            let runs = convertInlines(heading.inlineChildren, style: InlineStyle())
            return .heading(id: nextId("h\(heading.level)"), level: heading.level, runs: runs)

        case let paragraph as Paragraph:
            // Check if paragraph is solely a block math placeholder
            let plain = paragraph.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let latex = mathPlaceholders[plain] {
                return .mathBlock(id: nextId("math"), latex: latex)
            }
            // Check if paragraph is a standalone image
            let children = Array(paragraph.inlineChildren)
            if children.count == 1, let img = children.first as? Image, let src = img.source {
                return .image(id: nextId("img"), source: src, alt: img.plainText)
            }
            let runs = convertInlines(paragraph.inlineChildren, style: InlineStyle())
            return .paragraph(id: nextId("p"), runs: runs)

        case let codeBlock as CodeBlock:
            let lang = (codeBlock.language ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let code = codeBlock.code.hasSuffix("\n") ? String(codeBlock.code.dropLast()) : codeBlock.code
            if lang == "mermaid" {
                return .mermaid(id: nextId("mermaid"), code: code)
            }
            if lang == "math" || lang == "latex" || lang == "katex" {
                return .mathBlock(id: nextId("math"), latex: code)
            }
            return .codeBlock(id: nextId("code"), language: lang, code: code)

        case let table as Table:
            let alignments: [TableColumnAlignment] = table.columnAlignments.map { align in
                switch align {
                case .left: return .left
                case .center: return .center
                case .right: return .right
                case .none: return .none
                }
            }
            var headers: [[InlineRun]] = []
            for cell in table.head.cells {
                headers.append(convertInlines(cell.inlineChildren, style: InlineStyle()))
            }
            var rows: [[[InlineRun]]] = []
            for row in table.body.rows {
                var rowCells: [[InlineRun]] = []
                for cell in row.cells {
                    rowCells.append(convertInlines(cell.inlineChildren, style: InlineStyle()))
                }
                rows.append(rowCells)
            }
            return .table(id: nextId("tbl"), alignments: alignments, headers: headers, rows: rows)

        case let quote as BlockQuote:
            let inner = convert(quote.children)
            return .blockquote(id: nextId("quote"), blocks: inner)

        case let list as UnorderedList:
            let items = convertListItems(list.listItems)
            return .list(id: nextId("ul"), ordered: false, startIndex: 1, items: items)

        case let list as OrderedList:
            let items = convertListItems(list.listItems)
            return .list(id: nextId("ol"), ordered: true, startIndex: Int(list.startIndex), items: items)

        case is ThematicBreak:
            return .thematicBreak(id: nextId("hr"))

        case let html as HTMLBlock:
            let trimmed = html.rawHTML.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return nil }
            return .paragraph(id: nextId("html"), runs: [.text(trimmed, style: InlineStyle())])

        default:
            return nil
        }
    }

    private mutating func convertListItems(_ listItems: LazyMapSequence<MarkupChildren, ListItem>) -> [ListItemBlock] {
        var result: [ListItemBlock] = []
        for item in listItems {
            let itemId = nextId("li")
            let checkbox: Bool?
            switch item.checkbox {
            case .checked: checkbox = true
            case .unchecked: checkbox = false
            case .none: checkbox = nil
            }
            let inner = convert(item.children)
            result.append(ListItemBlock(id: itemId, checkbox: checkbox, blocks: inner))
        }
        return result
    }

    private func convertInlines(_ inlines: LazyMapSequence<MarkupChildren, InlineMarkup>, style: InlineStyle) -> [InlineRun] {
        var runs: [InlineRun] = []
        for inline in inlines {
            appendInline(inline, style: style, to: &runs)
        }
        return runs
    }

    private func appendInline(_ node: Markup, style: InlineStyle, to runs: inout [InlineRun]) {
        switch node {
        case let text as Text:
            runs.append(contentsOf: splitInlineMath(text.string, style: style))

        case let strong as Strong:
            var s = style
            s.isBold = true
            for child in strong.inlineChildren {
                appendInline(child, style: s, to: &runs)
            }

        case let emphasis as Emphasis:
            var s = style
            s.isItalic = true
            for child in emphasis.inlineChildren {
                appendInline(child, style: s, to: &runs)
            }

        case let strike as Strikethrough:
            var s = style
            s.isStrikethrough = true
            for child in strike.inlineChildren {
                appendInline(child, style: s, to: &runs)
            }

        case let code as InlineCode:
            var s = style
            s.isCode = true
            runs.append(.text(code.code, style: s))

        case let link as Link:
            var s = style
            if let dest = link.destination {
                if dest.hasPrefix("/") {
                    s.linkURL = URL(fileURLWithPath: dest)
                } else {
                    s.linkURL = URL(string: dest)
                }
            }
            for child in link.inlineChildren {
                appendInline(child, style: s, to: &runs)
            }

        case let img as Image:
            if let src = img.source {
                runs.append(.image(source: src, alt: img.plainText))
            }

        case let html as InlineHTML:
            let raw = html.rawHTML.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if raw == "<br>" || raw == "<br/>" || raw == "<br />" {
                runs.append(.lineBreak)
            } else if !raw.hasPrefix("<") || !raw.hasSuffix(">") {
                runs.append(.text(html.rawHTML, style: style))
            }

        case is SoftBreak:
            runs.append(.lineBreak)

        case is LineBreak:
            runs.append(.lineBreak)

        default:
            break
        }
    }

    /// Splits `$...$` and `\(...\)` inline math from plain text segments.
    private func splitInlineMath(_ input: String, style: InlineStyle) -> [InlineRun] {
        let decoded = insertCJKLatinSpacing(decodeHTMLEntities(input))
        guard decoded.contains("$") || decoded.contains("\\(") else {
            return [.text(decoded, style: style)]
        }

        var runs: [InlineRun] = []
        var buffer = ""
        var idx = decoded.startIndex

        while idx < decoded.endIndex {
            // Check \( ... \)
            if decoded[idx...].hasPrefix("\\(") {
                let afterOpen = decoded.index(idx, offsetBy: 2)
                if let closeRange = decoded[afterOpen...].range(of: "\\)") {
                    if !buffer.isEmpty {
                        runs.append(.text(buffer, style: style))
                        buffer = ""
                    }
                    let latex = String(decoded[afterOpen..<closeRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if !latex.isEmpty {
                        runs.append(.math(latex))
                    }
                    idx = closeRange.upperBound
                    continue
                }
            }

            // Check $...$ (avoid $$ and escaped \$)
            if decoded[idx] == "$" {
                let prevIsBackslash = idx > decoded.startIndex && decoded[decoded.index(before: idx)] == "\\"
                let nextIdx = decoded.index(after: idx)
                let nextIsDollar = nextIdx < decoded.endIndex && decoded[nextIdx] == "$"
                if !prevIsBackslash && !nextIsDollar && nextIdx < decoded.endIndex {
                    var scan = nextIdx
                    var foundClose: String.Index?
                    while scan < decoded.endIndex {
                        if decoded[scan] == "$" && decoded[decoded.index(before: scan)] != "\\" {
                            foundClose = scan
                            break
                        }
                        scan = decoded.index(after: scan)
                    }
                    if let closeIdx = foundClose {
                        let candidate = String(decoded[nextIdx..<closeIdx])
                        let trimmed = candidate.trimmingCharacters(in: .whitespaces)
                        let looksLikeCurrency = candidate.first?.isNumber == true && candidate.contains(" ")
                        if !trimmed.isEmpty && !looksLikeCurrency {
                            if !buffer.isEmpty {
                                runs.append(.text(buffer, style: style))
                                buffer = ""
                            }
                            runs.append(.math(trimmed))
                            idx = decoded.index(after: closeIdx)
                            continue
                        }
                    }
                }
            }

            buffer.append(decoded[idx])
            idx = decoded.index(after: idx)
        }

        if !buffer.isEmpty {
            runs.append(.text(buffer, style: style))
        }
        return runs
    }

    private func insertCJKLatinSpacing(_ s: String) -> String {
        guard s.count >= 2 else { return s }
        var out = ""
        out.reserveCapacity(s.count + 8)
        var prevScalar: Unicode.Scalar?
        for scalar in s.unicodeScalars {
            if let prev = prevScalar {
                let prevCJK = isCJKScalar(prev)
                let currCJK = isCJKScalar(scalar)
                let prevASCII = isASCIIAlphaNum(prev)
                let currASCII = isASCIIAlphaNum(scalar)
                if (prevCJK && currASCII) || (prevASCII && currCJK) {
                    out.append("\u{2006}")
                }
            }
            out.unicodeScalars.append(scalar)
            prevScalar = scalar
        }
        return out
    }

    private func isCJKScalar(_ sc: Unicode.Scalar) -> Bool {
        let v = sc.value
        return (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
    }

    private func isASCIIAlphaNum(_ sc: Unicode.Scalar) -> Bool {
        let v = sc.value
        return (0x30...0x39).contains(v) || (0x41...0x5A).contains(v) || (0x61...0x7A).contains(v)
    }

    private func decodeHTMLEntities(_ s: String) -> String {
        guard s.contains("&") else { return s }
        return s
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: "\u{00A0}")
    }
}
