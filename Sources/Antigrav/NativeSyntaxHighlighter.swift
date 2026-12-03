import AppKit
import Foundation
import SwiftUI

struct CodeThemePalette {
    let text: NSColor
    let keyword: NSColor
    let string: NSColor
    let comment: NSColor
    let number: NSColor
    let type: NSColor
    let function: NSColor

    static func palette(isDark: Bool, isWarm: Bool) -> CodeThemePalette {
        if isDark {
            return CodeThemePalette(
                text: NSColor(calibratedWhite: 0.92, alpha: 1),
                keyword: NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.68, alpha: 1),
                string: NSColor(calibratedRed: 0.98, green: 0.76, blue: 0.45, alpha: 1),
                comment: NSColor(calibratedRed: 0.52, green: 0.56, blue: 0.64, alpha: 1),
                number: NSColor(calibratedRed: 0.74, green: 0.65, blue: 0.98, alpha: 1),
                type: NSColor(calibratedRed: 0.46, green: 0.82, blue: 0.98, alpha: 1),
                function: NSColor(calibratedRed: 0.52, green: 0.88, blue: 0.66, alpha: 1)
            )
        } else if isWarm {
            return CodeThemePalette(
                text: NSColor(calibratedRed: 0.17, green: 0.15, blue: 0.12, alpha: 1),
                keyword: NSColor(calibratedRed: 0.64, green: 0.18, blue: 0.40, alpha: 1),
                string: NSColor(calibratedRed: 0.60, green: 0.36, blue: 0.08, alpha: 1),
                comment: NSColor(calibratedRed: 0.48, green: 0.45, blue: 0.39, alpha: 1),
                number: NSColor(calibratedRed: 0.25, green: 0.32, blue: 0.68, alpha: 1),
                type: NSColor(calibratedRed: 0.12, green: 0.44, blue: 0.56, alpha: 1),
                function: NSColor(calibratedRed: 0.16, green: 0.48, blue: 0.28, alpha: 1)
            )
        } else {
            return CodeThemePalette(
                text: NSColor(calibratedWhite: 0.13, alpha: 1),
                keyword: NSColor(calibratedRed: 0.68, green: 0.15, blue: 0.47, alpha: 1),
                string: NSColor(calibratedRed: 0.76, green: 0.22, blue: 0.14, alpha: 1),
                comment: NSColor(calibratedRed: 0.42, green: 0.47, blue: 0.53, alpha: 1),
                number: NSColor(calibratedRed: 0.11, green: 0.24, blue: 0.78, alpha: 1),
                type: NSColor(calibratedRed: 0.11, green: 0.43, blue: 0.61, alpha: 1),
                function: NSColor(calibratedRed: 0.20, green: 0.48, blue: 0.24, alpha: 1)
            )
        }
    }
}

@MainActor
final class NativeSyntaxHighlighter {
    static let shared = NativeSyntaxHighlighter()

    private struct CacheKey: Hashable {
        let language: String
        let codeHash: Int
        let themeKey: Int
        let fontSize: CGFloat
    }

    private var cache: [CacheKey: AttributedString] = [:]
    private let maxEntries = 400

    private static let keywordRegex = try! NSRegularExpression(
        pattern: #"\b(func|let|var|struct|class|enum|protocol|extension|import|return|if|else|switch|case|default|for|while|in|guard|defer|async|await|throws|throw|try|catch|private|public|internal|fileprivate|static|final|override|mutating|weak|self|Self|nil|true|false|def|from|as|with|yield|lambda|None|True|False|const|function|export|interface|type|implements|extends|new|this|super|null|undefined|fn|pub|mod|use|impl|trait|match|mut|crate|package|go|chan|select|SELECT|FROM|WHERE|INSERT|UPDATE|DELETE|JOIN|LEFT|RIGHT|INNER|ON|GROUP|BY|ORDER|LIMIT|AS|AND|OR|NOT|NULL)\b"#
    )
    private static let typeRegex = try! NSRegularExpression(pattern: #"\b[A-Z][A-Za-z0-9_]*\b"#)
    private static let numberRegex = try! NSRegularExpression(pattern: #"\b0x[0-9A-Fa-f]+\b|\b\d+(?:\.\d+)?\b"#)
    private static let stringRegex = try! NSRegularExpression(pattern: #"\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'"#)
    private static let commentRegex = try! NSRegularExpression(pattern: #"//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/"#)

    func highlight(code: String, language: String, fontSize: CGFloat, isDark: Bool, isWarm: Bool) -> AttributedString {
        let themeKey = (isDark ? 1 : 0) + (isWarm ? 2 : 0)
        let key = CacheKey(language: language, codeHash: code.hashValue, themeKey: themeKey, fontSize: fontSize)
        if let cached = cache[key] {
            return cached
        }

        let palette = CodeThemePalette.palette(isDark: isDark, isWarm: isWarm)
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let mutable = NSMutableAttributedString(
            string: code,
            attributes: [
                .font: font,
                .foregroundColor: palette.text
            ]
        )

        // Skip regex highlighting for huge blocks (> 30k chars) to guarantee instant frame times
        if code.count <= 30_000 {
            let fullRange = NSRange(location: 0, length: (code as NSString).length)

            Self.numberRegex.enumerateMatches(in: code, range: fullRange) { match, _, _ in
                if let r = match?.range {
                    mutable.addAttribute(.foregroundColor, value: palette.number, range: r)
                }
            }

            Self.typeRegex.enumerateMatches(in: code, range: fullRange) { match, _, _ in
                if let r = match?.range {
                    mutable.addAttribute(.foregroundColor, value: palette.type, range: r)
                }
            }

            Self.keywordRegex.enumerateMatches(in: code, range: fullRange) { match, _, _ in
                if let r = match?.range {
                    mutable.addAttribute(.foregroundColor, value: palette.keyword, range: r)
                }
            }

            // Strings and comments override inner tokens
            Self.stringRegex.enumerateMatches(in: code, range: fullRange) { match, _, _ in
                if let r = match?.range {
                    mutable.addAttribute(.foregroundColor, value: palette.string, range: r)
                }
            }

            if language != "markdown" && language != "md" {
                Self.commentRegex.enumerateMatches(in: code, range: fullRange) { match, _, _ in
                    if let r = match?.range {
                        mutable.addAttribute(.foregroundColor, value: palette.comment, range: r)
                    }
                }
            }
        }

        let result = AttributedString(mutable)
        if cache.count >= maxEntries {
            cache.removeAll(keepingCapacity: true)
        }
        cache[key] = result
        return result
    }
}
