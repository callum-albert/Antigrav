import SwiftUI

func copyMarkdown(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}

struct NativeMarkdown: View, Equatable {
    let source: String
    var base: URL? = nil
    var preview: ((NSImage) -> Void)? = nil
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.source == rhs.source && lhs.base == rhs.base
    }
    private enum Block {
        case prose(String), code(String, String), table([[String]]), image(String)
    }
    private var blocks: [Block] {
        let lines = source.components(separatedBy: "\n")
        var result: [Block] = [], prose: [String] = []
        func flush() {
            if !prose.isEmpty { result.append(.prose(prose.joined(separator: "\n"))); prose.removeAll() }
        }
        func cells(_ line: String) -> [String] {
            line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                .components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }
        var i = 0
        while i < lines.count {
            let line = lines[i]
            i += 1
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                flush()
                let fence = String(line.prefix(3))
                var body: [String] = []
                while i < lines.count && !lines[i].hasPrefix(fence) { body.append(lines[i]); i += 1 }
                i += 1
                result.append(.code(String(line.dropFirst(3)), body.joined(separator: "\n")))
            } else if i < lines.count && line.contains("|") && cells(lines[i]).allSatisfy({ $0.range(of: "^:?-{3,}:?$", options: .regularExpression) != nil }) {
                flush()
                var rows = [cells(line)]
                i += 1
                while i < lines.count && lines[i].contains("|") { rows.append(cells(lines[i])); i += 1 }
                result.append(.table(rows))
            } else if line.hasPrefix("!["), line.hasSuffix(")"), let start = line.range(of: "]("), preview != nil {
                flush()
                result.append(.image(String(line[start.upperBound...].dropLast()).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))))
            } else { prose.append(line) }
        }
        flush()
        return result
    }
    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace), baseURL: base)) ?? AttributedString(s)
    }
    private func formatted(_ source: String) -> AttributedString {
        var result = AttributedString()
        for (index, line) in source.components(separatedBy: "\n").enumerated() {
            if index > 0 { result += AttributedString("\n") }
            let depth = line.prefix { $0 == "#" }.count
            if (1...6).contains(depth), line.dropFirst(depth).first == " " {
                var heading = inline(String(line.dropFirst(depth + 1)))
                heading.font = depth == 1 ? .title.bold() : .headline
                result += heading
            } else if line.hasPrefix("> ") {
                var quote = inline("│ " + line.dropFirst(2))
                quote.foregroundColor = .secondary
                result += quote
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                result += inline("• " + line.dropFirst(2))
            } else { result += inline(line) }
        }
        return result
    }
    private func highlighted(_ code: String) -> AttributedString {
        var output = AttributedString(code)
        let keywords = #"\b(func|let|var|class|struct|return|if|else|guard|import|def|for|while|in|async|await|const|function|true|false|null)\b"#
        if let regex = try? NSRegularExpression(pattern: keywords) {
            for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                if let r = Range(match.range, in: code), let range = Range(r, in: output) { output[range].foregroundColor = .purple }
            }
        }
        return output
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .image(let path):
                    if let base, let preview { ChatThumbnail(source: path, root: base, preview: preview) }
                case .prose(let text): Text(formatted(text))
                case .code(let language, let code):
                    VStack(alignment: .leading) {
                        HStack {
                            Text(language.isEmpty ? "代码" : language).font(.caption)
                            Spacer()
                            Button { copyMarkdown(code) } label: { Image(systemName: "doc.on.doc") }.help("复制代码")
                        }
                        ScrollView(.horizontal) { Text(highlighted(code)).font(.system(.body, design: .monospaced)) }
                    }.padding(8).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                case .table(let rows):
                    ScrollView(.horizontal) {
                        Grid(alignment: .leading) {
                            ForEach(rows.indices, id: \.self) { row in
                                GridRow {
                                    ForEach(rows[row].indices, id: \.self) { col in Text(inline(rows[row][col])).bold(row == 0) }
                                }
                                Divider()
                            }
                        }
                    }
                }
            }
        }.textSelection(.enabled)
    }
}
