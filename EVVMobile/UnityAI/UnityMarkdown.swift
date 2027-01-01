import SwiftUI

// Unity AI (2027-01-01) — lightweight Markdown for chat bubbles on iOS 15+.
// Fenced code blocks become monospaced cards; everything else is split into
// paragraphs / bullet lines / headings and rendered through Foundation's
// AttributedString(markdown:) for inline bold, italics, links and `code`.

enum UnityMarkdownBlock: Equatable, Identifiable {
    case paragraph(String)
    case heading(String, Int)
    case bullet([String])
    case numbered([String])
    case code(String, String?)
    case quote(String)
    case rule

    var id: String {
        switch self {
        case .paragraph(let s): return "p" + s
        case .heading(let s, let l): return "h\(l)" + s
        case .bullet(let l): return "b" + l.joined(separator: "|")
        case .numbered(let l): return "n" + l.joined(separator: "|")
        case .code(let s, let lang): return "c" + (lang ?? "") + s
        case .quote(let s): return "q" + s
        case .rule: return "rule-\(UUID().uuidString)"
        }
    }
}

enum UnityMarkdown {
    static func blocks(_ text: String) -> [UnityMarkdownBlock] {
        var out: [UnityMarkdownBlock] = []
        var para: [String] = []
        var bullets: [String] = []
        var numbers: [String] = []
        var code: [String]? = nil
        var codeLang: String? = nil

        func flushPara() {
            if !para.isEmpty { out.append(.paragraph(para.joined(separator: " "))); para = [] }
        }
        func flushLists() {
            if !bullets.isEmpty { out.append(.bullet(bullets)); bullets = [] }
            if !numbers.isEmpty { out.append(.numbered(numbers)); numbers = [] }
        }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.replacingOccurrences(of: "\r", with: "")
            if let c = code {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    out.append(.code(c.joined(separator: "\n"), codeLang))
                    code = nil; codeLang = nil
                } else {
                    code = c + [line]
                }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flushPara(); flushLists()
                code = []
                let lang = trimmed.dropFirst(3).trimmingCharacters(in: .whitespaces)
                codeLang = lang.isEmpty ? nil : String(lang)
                continue
            }
            if trimmed.isEmpty { flushPara(); flushLists(); continue }
            if trimmed == "---" || trimmed == "***" { flushPara(); flushLists(); out.append(.rule); continue }
            if trimmed.hasPrefix("#") {
                flushPara(); flushLists()
                let level = trimmed.prefix(while: { $0 == "#" }).count
                out.append(.heading(trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces), min(level, 3)))
                continue
            }
            if trimmed.hasPrefix("> ") || trimmed == ">" {
                flushPara(); flushLists()
                out.append(.quote(String(trimmed.dropFirst(1)).trimmingCharacters(in: .whitespaces)))
                continue
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                flushPara()
                if !numbers.isEmpty { out.append(.numbered(numbers)); numbers = [] }
                bullets.append(String(trimmed.dropFirst(2)))
                continue
            }
            if let dot = trimmed.firstIndex(of: "."), trimmed.distance(from: trimmed.startIndex, to: dot) <= 3,
               Int(trimmed[trimmed.startIndex..<dot]) != nil, trimmed.index(after: dot) < trimmed.endIndex,
               trimmed[trimmed.index(after: dot)] == " " {
                flushPara()
                if !bullets.isEmpty { out.append(.bullet(bullets)); bullets = [] }
                numbers.append(String(trimmed[trimmed.index(dot, offsetBy: 2)...]))
                continue
            }
            flushLists()
            para.append(trimmed)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"), codeLang)) }
        flushPara(); flushLists()
        return out
    }

    /// Inline markdown → AttributedString; falls back to plain text on parse errors.
    /// [text](https://…) links come from the Markdown parser; bare http(s) URLs
    /// are auto-linked afterwards so they're tappable in Text too.
    static func inline(_ s: String) -> AttributedString {
        if let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return autolink(a)
        }
        return autolink(AttributedString(s))
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Adds `.link` to bare http(s) URLs that aren't already part of a link run.
    static func autolink(_ input: AttributedString) -> AttributedString {
        guard let detector = detector else { return input }
        var a = input
        let plain = String(a.characters)
        let ns = NSRange(plain.startIndex..<plain.endIndex, in: plain)
        for match in detector.matches(in: plain, options: [], range: ns) {
            guard let url = match.url, UnityLinks.isWeb(url),
                  let r = Range(match.range, in: plain) else { continue }
            let lo = plain.distance(from: plain.startIndex, to: r.lowerBound)
            let hi = plain.distance(from: plain.startIndex, to: r.upperBound)
            let start = a.characters.index(a.startIndex, offsetBy: lo)
            let end = a.characters.index(a.startIndex, offsetBy: hi)
            let range = start..<end
            if a[range].runs.contains(where: { $0.link != nil }) { continue }
            a[range].link = url
        }
        return a
    }
}

/// Helpers for rendering server-provided result / preview links.
enum UnityLinks {
    static func isWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    /// Returns a URL only when the whole (trimmed) string is a valid http(s) URL.
    static func webURL(_ s: String?) -> URL? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty,
              !t.contains(" "), let url = URL(string: t), isWeb(url) else { return nil }
        return url
    }

    /// host + path, truncated to `limit` characters for compact display.
    static func display(_ url: URL, limit: Int = 60) -> String {
        var s = (url.host ?? "") + url.path
        if s.hasSuffix("/") { s.removeLast() }
        if s.count > limit { s = String(s.prefix(limit - 1)) + "…" }
        return s
    }
}

struct UnityMarkdownView: View {
    let text: String
    var foreground: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(UnityMarkdown.blocks(text)) { block in
                switch block {
                case .paragraph(let s):
                    Text(UnityMarkdown.inline(s)).foregroundColor(foreground)
                case .heading(let s, let level):
                    Text(UnityMarkdown.inline(s))
                        .font(level == 1 ? .title3.bold() : (level == 2 ? .headline : .subheadline.bold()))
                        .foregroundColor(foreground)
                case .bullet(let lines):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                            HStack(alignment: .top, spacing: 6) {
                                Text("•").foregroundColor(foreground.opacity(0.7))
                                Text(UnityMarkdown.inline(l)).foregroundColor(foreground)
                            }
                        }
                    }
                case .numbered(let lines):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(i + 1).").foregroundColor(foreground.opacity(0.7)).monospacedDigit()
                                Text(UnityMarkdown.inline(l)).foregroundColor(foreground)
                            }
                        }
                    }
                case .code(let s, let lang):
                    VStack(alignment: .leading, spacing: 4) {
                        if let lang = lang {
                            Text(lang).font(.caption2).foregroundColor(.secondary)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(s).font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.25))
                    .cornerRadius(8)
                case .quote(let s):
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle().fill(foreground.opacity(0.4)).frame(width: 3)
                        Text(UnityMarkdown.inline(s)).foregroundColor(foreground.opacity(0.9)).italic()
                    }
                case .rule:
                    Rectangle().fill(foreground.opacity(0.2)).frame(height: 1)
                }
            }
        }
    }
}
