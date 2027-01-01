import SwiftUI

// Unity AI (2027-01-01) — lightweight Markdown for chat bubbles on iOS 15+.
// Block parser (paragraphs, headings, nested bullets, numbered lists, quotes,
// rules, fenced code, GFM pipe tables) + inline AttributedString rendering
// (bold / italic / links / inline code / bare-URL autolink).
//
// The server appends an audit tail (Plan / **What I did** / Sources) after a
// '<!--unity:details-->' marker. UnityAnswerSplit separates it so the bubble
// shows only the answer and the tail lives behind a "Details" chip.

struct UnityListItem: Equatable {
    var text: String
    /// 0 = top level, 1 = nested (2+ spaces / tab of indent).
    var level: Int
    /// True for "1." items, false for "-", "*", "+", "•".
    var ordered: Bool

    init(_ text: String, level: Int = 0, ordered: Bool = false) {
        self.text = text
        self.level = level
        self.ordered = ordered
    }
}

enum UnityMarkdownBlock: Equatable, Identifiable {
    case paragraph(String)
    case heading(String, Int)
    case bullet([UnityListItem])
    case numbered([UnityListItem])
    case code(String, String?)
    case quote(String)
    case rule
    case table(headers: [String], rows: [[String]])

    var id: String {
        switch self {
        case .paragraph(let s): return "p" + s
        case .heading(let s, let l): return "h\(l)" + s
        case .bullet(let l): return "b" + l.map { "\($0.level)\($0.text)" }.joined(separator: "|")
        case .numbered(let l): return "n" + l.map { "\($0.level)\($0.text)" }.joined(separator: "|")
        case .code(let s, let lang): return "c" + (lang ?? "") + s
        case .quote(let s): return "q" + s
        case .rule: return "rule-\(UUID().uuidString)"
        case .table(let h, let r): return "t" + h.joined(separator: "|") + "#\(r.count)" + (r.first?.joined(separator: "|") ?? "")
        }
    }
}

enum UnityMarkdown {
    // MARK: Blocks

    static func blocks(_ text: String) -> [UnityMarkdownBlock] {
        var out: [UnityMarkdownBlock] = []
        var para: [String] = []
        var bullets: [UnityListItem] = []
        var numbers: [UnityListItem] = []
        var code: [String]? = nil
        var codeLang: String? = nil

        func flushPara() {
            if !para.isEmpty { out.append(.paragraph(para.joined(separator: " "))); para = [] }
        }
        func flushLists() {
            if !bullets.isEmpty { out.append(.bullet(bullets)); bullets = [] }
            if !numbers.isEmpty { out.append(.numbered(numbers)); numbers = [] }
        }

        let lines = text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]
            i += 1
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
            // HTML comments (incl. the details marker) are never shown.
            if trimmed.hasPrefix("<!--") && trimmed.hasSuffix("-->") { continue }

            // GFM pipe table: header row + delimiter row (+ body rows).
            if trimmed.contains("|"), i < lines.count, let headers = tableHeader(trimmed, delimiter: lines[i]) {
                flushPara(); flushLists()
                i += 1 // consume the delimiter row
                var rows: [[String]] = []
                while i < lines.count {
                    let t = lines[i].trimmingCharacters(in: .whitespaces)
                    guard !t.isEmpty, t.contains("|") else { break }
                    var cells = splitTableRow(t)
                    if cells.count < headers.count { cells += Array(repeating: "", count: headers.count - cells.count) }
                    if cells.count > headers.count { cells = Array(cells.prefix(headers.count)) }
                    rows.append(cells)
                    i += 1
                }
                out.append(.table(headers: headers, rows: rows))
                continue
            }

            if isRule(trimmed) { flushPara(); flushLists(); out.append(.rule); continue }
            if let (level, title) = heading(trimmed) {
                flushPara(); flushLists()
                out.append(.heading(title, level))
                continue
            }
            if trimmed.hasPrefix("> ") || trimmed == ">" {
                flushPara(); flushLists()
                out.append(.quote(String(trimmed.dropFirst(1)).trimmingCharacters(in: .whitespaces)))
                continue
            }

            let indent = indentWidth(line)
            let level = indent >= 2 ? 1 : 0
            if let item = bulletText(trimmed) {
                flushPara()
                if level == 1 && !numbers.isEmpty {
                    numbers.append(UnityListItem(item, level: 1, ordered: false))
                } else {
                    if !numbers.isEmpty { out.append(.numbered(numbers)); numbers = [] }
                    bullets.append(UnityListItem(item, level: bullets.isEmpty ? 0 : level, ordered: false))
                }
                continue
            }
            if let item = numberedText(trimmed) {
                flushPara()
                if level == 1 && !bullets.isEmpty {
                    bullets.append(UnityListItem(item, level: 1, ordered: true))
                } else {
                    if !bullets.isEmpty { out.append(.bullet(bullets)); bullets = [] }
                    numbers.append(UnityListItem(item, level: numbers.isEmpty ? 0 : level, ordered: true))
                }
                continue
            }
            // Indented continuation of the previous list item.
            if indent >= 2 && (!bullets.isEmpty || !numbers.isEmpty) {
                if !numbers.isEmpty { numbers[numbers.count - 1].text += " " + trimmed }
                else { bullets[bullets.count - 1].text += " " + trimmed }
                continue
            }
            flushLists()
            para.append(trimmed)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"), codeLang)) }
        flushPara(); flushLists()
        return out
    }

    /// True when a paragraph still carries raw GFM table syntax (i.e. a table the
    /// parser failed to recognise). UI/unit tests assert this is false.
    static func containsRawTable(_ rendered: [UnityMarkdownBlock]) -> Bool {
        for b in rendered {
            if case .paragraph(let s) = b {
                let t = s.trimmingCharacters(in: .whitespaces)
                if t.contains("|---") || t.contains("| ---") || t.contains("|:--") || t.hasPrefix("|") { return true }
            }
        }
        return false
    }

    // MARK: Block helpers

    private static func indentWidth(_ line: String) -> Int {
        var n = 0
        for ch in line {
            if ch == " " { n += 1 } else if ch == "\t" { n += 4 } else { break }
        }
        return n
    }

    private static func isRule(_ t: String) -> Bool {
        let compact = t.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    /// "# Title" … "###### Title" (a space is required, so "#hashtag" stays text).
    private static func heading(_ t: String) -> (Int, String)? {
        guard t.hasPrefix("#") else { return nil }
        let level = t.prefix(while: { $0 == "#" }).count
        guard level <= 6 else { return nil }
        let rest = t.dropFirst(level)
        guard rest.isEmpty || rest.first == " " else { return nil }
        var title = rest.trimmingCharacters(in: .whitespaces)
        // Optional closing hashes: "## Title ##"
        while title.hasSuffix("#") { title.removeLast() }
        return (level, title.trimmingCharacters(in: .whitespaces))
    }

    private static func bulletText(_ t: String) -> String? {
        for m in ["- ", "* ", "+ ", "• "] where t.hasPrefix(m) {
            return String(t.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    private static func numberedText(_ t: String) -> String? {
        let digits = t.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty, digits.count <= 3 else { return nil }
        let rest = t.dropFirst(digits.count)
        guard let marker = rest.first, marker == "." || marker == ")" else { return nil }
        let after = rest.dropFirst()
        guard after.first == " " else { return nil }
        return after.trimmingCharacters(in: .whitespaces)
    }

    /// Returns the header cells when 'header' + 'delimiter' form a GFM table start.
    static func tableHeader(_ header: String, delimiter: String) -> [String]? {
        let d = delimiter.trimmingCharacters(in: .whitespaces)
        guard !d.isEmpty, d.contains("-") else { return nil }
        let delimCells = splitTableRow(d)
        guard !delimCells.isEmpty, delimCells.allSatisfy(isDelimiterCell) else { return nil }
        // A lone "---" under a line is a rule/setext heading, not a table.
        guard d.contains("|") || delimCells.count > 1 else { return nil }
        let headers = splitTableRow(header)
        guard headers.count == delimCells.count else { return nil }
        return headers
    }

    private static func isDelimiterCell(_ c: String) -> Bool {
        var s = Substring(c)
        if s.hasPrefix(":") { s = s.dropFirst() }
        if s.hasSuffix(":") { s = s.dropLast() }
        return !s.isEmpty && s.allSatisfy { $0 == "-" }
    }

    /// Splits a pipe row into trimmed cells. Leading/trailing pipes are optional;
    /// "\|" is an escaped literal pipe.
    static func splitTableRow(_ row: String) -> [String] {
        var t = row.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }
        var cells: [String] = []
        var cur = ""
        var escaped = false
        for ch in t {
            if escaped {
                if ch != "|" { cur.append("\\") }
                cur.append(ch)
                escaped = false
            } else if ch == "\\" {
                escaped = true
            } else if ch == "|" {
                cells.append(cur.trimmingCharacters(in: .whitespaces))
                cur = ""
            } else {
                cur.append(ch)
            }
        }
        if escaped { cur.append("\\") }
        cells.append(cur.trimmingCharacters(in: .whitespaces))
        return cells
    }

    /// "$1,234.50", "-12", "98%", "(3.5)", "**42**" → true. Used to right-align /
    /// monospace numeric table values.
    static func isNumeric(_ s: String) -> Bool {
        var t = s.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: "()"))
        let allowed = CharacterSet(charactersIn: "0123456789.,$%+-−€£ ")
        guard t.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        return t.contains(where: { $0.isNumber })
    }

    // MARK: Inline

    /// Inline markdown → AttributedString; falls back to plain text on parse errors.
    /// [text](https://…) links come from the Markdown parser; bare http(s) URLs
    /// are auto-linked afterwards so they're tappable in Text too. Inline `code`
    /// gets a monospaced font on a tinted background.
    static func inline(_ s: String) -> AttributedString {
        let key = s as NSString
        if let hit = inlineCache.object(forKey: key) { return hit.value }
        let out: AttributedString
        if let a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            out = autolink(styleCode(a))
        } else {
            out = autolink(AttributedString(s))
        }
        inlineCache.setObject(Box(out), forKey: key)
        return out
    }

    // MARK: Caches (views re-render on every store change; parsing is pure)

    final class Box<T> { let value: T; init(_ v: T) { value = v } }
    private static let inlineCache: NSCache<NSString, Box<AttributedString>> = {
        let c = NSCache<NSString, Box<AttributedString>>(); c.countLimit = 2000; return c
    }()
    private static let blockCache: NSCache<NSString, Box<[UnityMarkdownBlock]>> = {
        let c = NSCache<NSString, Box<[UnityMarkdownBlock]>>(); c.countLimit = 300; return c
    }()

    /// `blocks(_:)` memoised by text (used by the views).
    static func cachedBlocks(_ text: String) -> [UnityMarkdownBlock] {
        let key = text as NSString
        if let hit = blockCache.object(forKey: key) { return hit.value }
        let b = blocks(text)
        blockCache.setObject(Box(b), forKey: key)
        return b
    }

    /// SwiftUI Text can't round per-run backgrounds, so inline code gets a
    /// tinted background padded with thin spaces (reads as a chip inside the flow).
    static func styleCode(_ input: AttributedString) -> AttributedString {
        var ranges: [Range<AttributedString.Index>] = []
        for run in input.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) { ranges.append(run.range) }
        }
        guard !ranges.isEmpty else { return input }
        var out = AttributedString()
        var cursor = input.startIndex
        for r in ranges {
            out.append(input[cursor..<r.lowerBound])
            var chip = AttributedString("\u{2009}") + AttributedString(input[r]) + AttributedString("\u{2009}")
            chip.font = Font.system(.callout, design: .monospaced)
            chip.backgroundColor = Color.secondary.opacity(0.16)
            out.append(chip)
            cursor = r.upperBound
        }
        out.append(input[cursor..<input.endIndex])
        return out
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

// MARK: - Answer / details split

/// Separates the user-facing answer from the server's audit tail
/// (Plan / **What I did** / Sources).
enum UnityAnswerSplit {
    static let marker = "<!--unity:details-->"

    /// Rebuilds a single content string from server-provided answer/details so the
    /// transcript can carry one string and the view splits it back deterministically.
    static func compose(answer: String, details: String?) -> String {
        let d = (details ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let a = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return d.isEmpty ? a : a + "\n\n" + marker + "\n\n" + d
    }

    static func split(_ content: String) -> (answer: String, details: String) {
        let text = content.replacingOccurrences(of: "\r", with: "")
        if let r = text.range(of: marker) {
            let answer = String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let details = String(text[r.upperBound...]).replacingOccurrences(of: marker, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return finalize(answer, details)
        }
        // Backward compat (build ≤41 history): the tail starts at the first
        // **What I did** / **Plan** / Sources heading outside a code fence.
        let lines = text.components(separatedBy: "\n")
        var inFence = false
        for (idx, line) in lines.enumerated() {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") { inFence.toggle(); continue }
            if inFence { continue }
            if isTailHeading(t) {
                let answer = lines[..<idx].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                let details = lines[idx...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                return finalize(answer, details)
            }
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), "")
    }

    /// Never leave the bubble empty: if everything is "tail", show it as the answer.
    private static func finalize(_ answer: String, _ details: String) -> (answer: String, details: String) {
        answer.isEmpty ? (details, "") : (answer, details)
    }

    static func isTailHeading(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("**What I did**") || t.hasPrefix("**Plan**") || t.hasPrefix("**Plan:**") || t.hasPrefix("**What I did:**") { return true }
        // Sources heading: "## Sources", "**Sources**", "**Sources:**", "Sources:" on its own line.
        var core = t
        let isHashHeading = core.hasPrefix("#")
        core = core.trimmingCharacters(in: CharacterSet(charactersIn: "#*_: "))
        guard core.lowercased() == "sources" else { return false }
        return isHashHeading || t.hasPrefix("**") || t.hasPrefix("__") || t.hasSuffix(":")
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

// MARK: - Views

struct UnityMarkdownView: View {
    let text: String
    var foreground: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(UnityMarkdown.cachedBlocks(text)) { block in
                switch block {
                case .paragraph(let s):
                    Text(UnityMarkdown.inline(s)).foregroundColor(foreground)
                        .fixedSize(horizontal: false, vertical: true)
                case .heading(let s, let level):
                    Text(UnityMarkdown.inline(s))
                        .font(Self.headingFont(level))
                        .foregroundColor(foreground)
                        .padding(.top, level <= 2 ? 4 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                case .bullet(let items):
                    UnityListView(items: items, ordered: false, foreground: foreground)
                case .numbered(let items):
                    UnityListView(items: items, ordered: true, foreground: foreground)
                case .code(let s, let lang):
                    UnityCodeBlockView(code: s, language: lang)
                case .quote(let s):
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle().fill(foreground.opacity(0.4)).frame(width: 3)
                        Text(UnityMarkdown.inline(s)).foregroundColor(foreground.opacity(0.9)).italic()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                case .rule:
                    Rectangle().fill(foreground.opacity(0.2)).frame(height: 1)
                case .table(let headers, let rows):
                    UnityTableView(headers: headers, rows: rows)
                }
            }
        }
    }

    static func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title2.bold()
        case 2: return .title3.bold()
        case 3: return .headline
        default: return .subheadline.bold()
        }
    }
}

struct UnityListView: View {
    let items: [UnityListItem]
    let ordered: Bool
    var foreground: Color = .primary

    /// Marker per item: top-level ordered items count 1…n; nested items count
    /// within their parent (ordered) or get a hollow bullet.
    private var markers: [String] {
        var top = 0
        var nested = 0
        return items.map { item in
            if item.level == 0 {
                top += 1; nested = 0
                return (ordered || item.ordered) ? "\(top)." : "•"
            }
            nested += 1
            return item.ordered ? "\(nested)." : "◦"
        }
    }

    var body: some View {
        let marks = markers
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(marks[i])
                        .foregroundColor(foreground.opacity(0.7))
                        .monospacedDigit()
                        .frame(minWidth: 12, alignment: .trailing)
                    Text(UnityMarkdown.inline(item.text)).foregroundColor(foreground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, CGFloat(item.level) * 18)
            }
        }
    }
}

struct UnityCodeBlockView: View {
    let code: String
    let language: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let lang = language {
                Text(lang).font(.caption2).foregroundColor(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .fixedSize(horizontal: true, vertical: true)
                    .textSelection(.enabled)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.tertiarySystemFill))
        .cornerRadius(8)
        .accessibilityIdentifier("unity.codeblock")
    }
}
