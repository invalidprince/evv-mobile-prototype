import Foundation

// MARK: - Cookbook (Recipe Inbox + Master Cookbook) — pure Foundation layer
//
// Nick forwards recipe URLs to focus_claw+recipes@fbhi.net (or pastes a URL in
// the app); the server fetches + parses them into ONE master cookbook. This
// file holds everything that does NOT need SwiftUI or the network: the wire
// models (lenient decoding — the dashboard lane owns the exact JSON), the
// endpoint table, request building, URL normalisation for the import form and
// the display formatting. It compiles standalone with swiftc so
// docs/cookbook-check/check.sh can exercise it offline.
//
// RULE: a recipe ALWAYS shows where it came from. Recipe.sourceDisplayName
// never returns empty when a source URL exists (falls back to the host), and
// the detail screen renders the source block unconditionally.

// MARK: Endpoint contract (reconcile with the dashboard lane)

/// Every cookbook route the app calls, relative to APIClient.baseURL
/// (which already ends in /api). Kept in ONE place so the parent can
/// re-point paths without touching the views.
enum CookbookEndpoints {
    static let root = "/me/cookbook"
    /// GET → CookbookStatus. 200 = feature on for this user; 403/404 = hidden.
    static let status = "\(root)/status"
    /// GET ?q=&limit=&offset=&archived=1 → CookbookListResponse.
    static let recipes = "\(root)/recipes"
    /// POST {url} → 201/200 {recipe} (parsed now) | 202 {status:"queued"} | 409 duplicate | 422 unparseable.
    static let importURL = "\(root)/recipes/import"
    /// GET → {recipe} (or a bare recipe object). PATCH {fields} → {recipe}.
    static func recipe(_ id: String) -> String { "\(root)/recipes/\(pathEscape(id))" }
    /// POST {archived: Bool} → {recipe}.
    static func archive(_ id: String) -> String { "\(root)/recipes/\(pathEscape(id))/archive" }

    static func pathEscape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? s
    }
}

/// Builds the URLRequests (no auth — APIClient stamps the bearer). Pure, so
/// tests can assert method/path/query/body without a network.
struct CookbookRequestBuilder {
    let baseURL: String

    func status() -> URLRequest { get(CookbookEndpoints.status) }

    func list(query: String?, archived: Bool = false, limit: Int = 200, offset: Int = 0) -> URLRequest {
        var items = [URLQueryItem(name: "limit", value: String(limit)),
                     URLQueryItem(name: "offset", value: String(offset))]
        let q = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !q.isEmpty { items.insert(URLQueryItem(name: "q", value: q), at: 0) }
        if archived { items.append(URLQueryItem(name: "archived", value: "1")) }
        return get(CookbookEndpoints.recipes, query: items)
    }

    func detail(id: String) -> URLRequest { get(CookbookEndpoints.recipe(id)) }

    func importURL(_ url: String) -> URLRequest {
        json("POST", CookbookEndpoints.importURL, body: ["url": url], timeout: 45)
    }

    func update(id: String, patch: RecipePatch) -> URLRequest {
        var r = URLRequest(url: make(CookbookEndpoints.recipe(id)))
        r.httpMethod = "PATCH"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = 20
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        r.httpBody = try? enc.encode(patch)
        return r
    }

    func archive(id: String, archived: Bool) -> URLRequest {
        json("POST", CookbookEndpoints.archive(id), body: ["archived": archived], timeout: 20)
    }

    // helpers
    private func make(_ path: String, query: [URLQueryItem] = []) -> URL {
        var comps = URLComponents(string: baseURL + path)!
        if !query.isEmpty { comps.queryItems = query }
        return comps.url!
    }
    private func get(_ path: String, query: [URLQueryItem] = []) -> URLRequest {
        var r = URLRequest(url: make(path, query: query))
        r.httpMethod = "GET"
        r.timeoutInterval = 15
        return r
    }
    private func json(_ method: String, _ path: String, body: [String: Any], timeout: TimeInterval) -> URLRequest {
        var r = URLRequest(url: make(path))
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.timeoutInterval = timeout
        r.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        return r
    }
}

// MARK: Wire models

/// One recipe. List rows may carry only the summary fields; detail fills the
/// rest. Decoding is deliberately lenient (camelCase OR snake_case keys,
/// numbers-as-strings, ISO-8601 durations, ingredients as strings OR objects)
/// so a server-side shape tweak degrades a field, never the whole list.
struct Recipe: Decodable, Identifiable, Equatable {
    let id: String
    var title: String
    var description: String?
    var ingredients: [String]
    var instructions: [String]
    var imageURL: String?
    var prepMinutes: Int?
    var cookMinutes: Int?
    var totalMinutes: Int?
    var servings: String?
    var sourceURL: String?
    var sourceName: String?
    var fetchedAt: String?
    var archived: Bool
    /// "email" | "app" | "web" — how it reached the inbox (optional).
    var importedVia: String?
    var tags: [String]

    init(id: String, title: String, description: String? = nil, ingredients: [String] = [],
         instructions: [String] = [], imageURL: String? = nil, prepMinutes: Int? = nil,
         cookMinutes: Int? = nil, totalMinutes: Int? = nil, servings: String? = nil,
         sourceURL: String? = nil, sourceName: String? = nil, fetchedAt: String? = nil,
         archived: Bool = false, importedVia: String? = nil, tags: [String] = []) {
        self.id = id; self.title = title; self.description = description
        self.ingredients = ingredients; self.instructions = instructions
        self.imageURL = imageURL; self.prepMinutes = prepMinutes; self.cookMinutes = cookMinutes
        self.totalMinutes = totalMinutes; self.servings = servings; self.sourceURL = sourceURL
        self.sourceName = sourceName; self.fetchedAt = fetchedAt; self.archived = archived
        self.importedVia = importedVia; self.tags = tags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CookbookKey.self)
        guard let id = c.flexString(["id", "recipeId", "recipe_id"]) else {
            throw DecodingError.keyNotFound(CookbookKey("id"), .init(codingPath: c.codingPath, debugDescription: "recipe without id"))
        }
        self.id = id
        let src = c.flexString(["sourceUrl", "sourceURL", "source_url", "url", "originalUrl", "original_url"])
        self.sourceURL = src
        let rawTitle = c.flexString(["title", "name"])
        self.title = rawTitle ?? (Recipe.host(of: src) ?? "Untitled recipe")
        self.description = c.flexString(["description", "summary"])
        self.ingredients = c.flexLines(["ingredients", "recipeIngredient", "ingredient_lines"])
        self.instructions = c.flexLines(["instructions", "recipeInstructions", "steps", "directions"])
        self.imageURL = c.flexString(["imageUrl", "imageURL", "image_url", "image"])
        self.prepMinutes = c.flexMinutes(["prepMinutes", "prep_minutes", "prepTime", "prep_time"])
        self.cookMinutes = c.flexMinutes(["cookMinutes", "cook_minutes", "cookTime", "cook_time"])
        self.totalMinutes = c.flexMinutes(["totalMinutes", "total_minutes", "totalTime", "total_time"])
        self.servings = c.flexString(["servings", "yield", "recipeYield", "recipe_yield"])
        self.sourceName = c.flexString(["sourceName", "source_name", "publisher", "siteName", "site_name"])
        self.fetchedAt = c.flexString(["fetchedAt", "fetched_at", "importedAt", "imported_at", "createdAt", "created_at"])
        self.archived = c.flexBool(["archived", "isArchived", "is_archived"]) ?? (c.flexString(["archivedAt", "archived_at"]) != nil)
        self.importedVia = c.flexString(["importedVia", "imported_via", "via", "channel"])
        self.tags = c.flexLines(["tags", "keywords"])
    }

    // Display ------------------------------------------------------------

    /// Publisher shown under every recipe. Never empty when a URL exists.
    var sourceDisplayName: String {
        if let n = sourceName?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty { return n }
        return Recipe.host(of: sourceURL) ?? "Unknown source"
    }

    var sourceLink: URL? {
        guard let s = sourceURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let u = URL(string: s), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host != nil else { return nil }
        return u
    }

    var imageLink: URL? {
        guard let s = imageURL, let u = URL(string: s), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return u
    }

    /// "Prep 15 min · Cook 1 hr 5 min · Total 1 hr 20 min" (only parts known).
    var timeSummary: String? {
        var parts: [String] = []
        if let p = prepMinutes, p > 0 { parts.append("Prep \(Recipe.formatMinutes(p))") }
        if let c = cookMinutes, c > 0 { parts.append("Cook \(Recipe.formatMinutes(c))") }
        if let t = totalMinutes, t > 0 { parts.append("Total \(Recipe.formatMinutes(t))") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Short row subtitle: total (or prep+cook) time and servings.
    var rowDetail: String? {
        var parts: [String] = []
        let sum = (prepMinutes ?? 0) + (cookMinutes ?? 0)
        let total = totalMinutes ?? (sum > 0 ? sum : nil)
        if let t = total, t > 0 { parts.append(Recipe.formatMinutes(t)) }
        if let s = servings?.trimmingCharacters(in: .whitespaces), !s.isEmpty {
            parts.append(Int(s) != nil ? "Serves \(s)" : s)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var fetchedDate: Date? { Recipe.parseTimestamp(fetchedAt) }

    /// Local search (server search is authoritative; this filters the loaded
    /// list instantly while typing / offline).
    func matches(_ query: String) -> Bool {
        let terms = query.lowercased().split(separator: " ").map(String.init)
        if terms.isEmpty { return true }
        let hay = ([title, description ?? "", sourceDisplayName, sourceURL ?? ""] + ingredients + tags)
            .joined(separator: "\n").lowercased()
        return terms.allSatisfy { hay.contains($0) }
    }

    static func formatMinutes(_ m: Int) -> String {
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) hr" : "\(h) hr \(r) min"
    }

    static func host(of url: String?) -> String? {
        guard let s = url, let h = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines))?.host, !h.isEmpty else { return nil }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    /// ISO-8601 duration ("PT1H30M", "P0DT45M", "PT90M") → minutes.
    static func parseISODuration(_ raw: String) -> Int? {
        let s = raw.uppercased().trimmingCharacters(in: .whitespaces)
        guard s.hasPrefix("P") else { return nil }
        var total = 0.0, number = "", inTime = false, sawUnit = false
        for ch in s.dropFirst() {
            if ch == "T" { inTime = true; continue }
            if ch.isNumber || ch == "." { number.append(ch); continue }
            guard let v = Double(number) else { return nil }
            number = ""; sawUnit = true
            switch (ch, inTime) {
            case ("D", _): total += v * 1440
            case ("H", true): total += v * 60
            case ("M", true): total += v
            case ("S", true): total += v / 60
            case ("W", false): total += v * 10080
            default: return nil
            }
        }
        return sawUnit && number.isEmpty ? Int(total.rounded()) : nil
    }

    static func parseTimestamp(_ s: String?) -> Date? {
        guard let s = s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        let p = DateFormatter()
        p.locale = Locale(identifier: "en_US_POSIX")
        p.timeZone = TimeZone(identifier: "UTC")
        for fmt in ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd"] {
            p.dateFormat = fmt
            if let d = p.date(from: s) { return d }
        }
        return nil
    }
}

/// List payload: {recipes:[...], total} — a bare array is accepted too.
/// Malformed rows are DROPPED (counted), never fail the whole list.
struct CookbookListResponse: Decodable {
    let recipes: [Recipe]
    let total: Int?
    let droppedRows: Int

    init(recipes: [Recipe], total: Int? = nil, droppedRows: Int = 0) {
        self.recipes = recipes; self.total = total; self.droppedRows = droppedRows
    }

    init(from decoder: Decoder) throws {
        if var arr = try? decoder.unkeyedContainer() {
            let (rows, dropped) = Self.lenientRows(&arr)
            self.init(recipes: rows, total: nil, droppedRows: dropped)
            return
        }
        let c = try decoder.container(keyedBy: CookbookKey.self)
        var rows: [Recipe] = [], dropped = 0
        for k in ["recipes", "items", "data", "results"] {
            if var arr = try? c.nestedUnkeyedContainer(forKey: CookbookKey(k)) {
                (rows, dropped) = Self.lenientRows(&arr)
                break
            }
        }
        self.init(recipes: rows, total: c.flexInt(["total", "count"]), droppedRows: dropped)
    }

    private static func lenientRows(_ arr: inout UnkeyedDecodingContainer) -> ([Recipe], Int) {
        var out: [Recipe] = [], dropped = 0
        while !arr.isAtEnd {
            if let r = try? arr.decode(Recipe.self) { out.append(r) }
            else { dropped += 1; _ = try? arr.decode(CookbookSkipValue.self) }
        }
        return (out, dropped)
    }
}

/// {recipe:{...}} or a bare recipe object.
struct RecipeEnvelope: Decodable {
    let recipe: Recipe
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CookbookKey.self)
        if let r = try? c.decode(Recipe.self, forKey: CookbookKey("recipe")) { recipe = r }
        else { recipe = try Recipe(from: decoder) }
    }
}

/// Email-inbox status card + feature gate.
struct CookbookStatus: Decodable, Equatable {
    var enabled: Bool
    var inboxAddress: String
    var recipeCount: Int?
    var lastEmailAt: String?
    var lastEmailStatus: String?
    var lastEmailSubject: String?
    var pendingImports: Int?
    var failedImports: Int?

    static let defaultInbox = "focus_claw+recipes@fbhi.net"

    init(enabled: Bool = true, inboxAddress: String = CookbookStatus.defaultInbox, recipeCount: Int? = nil,
         lastEmailAt: String? = nil, lastEmailStatus: String? = nil, lastEmailSubject: String? = nil,
         pendingImports: Int? = nil, failedImports: Int? = nil) {
        self.enabled = enabled; self.inboxAddress = inboxAddress; self.recipeCount = recipeCount
        self.lastEmailAt = lastEmailAt; self.lastEmailStatus = lastEmailStatus
        self.lastEmailSubject = lastEmailSubject; self.pendingImports = pendingImports; self.failedImports = failedImports
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CookbookKey.self)
        // Nested {inbox:{...}} is accepted as well as flat keys.
        let inbox = try? c.nestedContainer(keyedBy: CookbookKey.self, forKey: CookbookKey("inbox"))
        func s(_ keys: [String]) -> String? { c.flexString(keys) ?? inbox?.flexString(keys) }
        func i(_ keys: [String]) -> Int? { c.flexInt(keys) ?? inbox?.flexInt(keys) }
        enabled = c.flexBool(["enabled", "available"]) ?? true
        inboxAddress = s(["inboxAddress", "inbox_address", "address", "email"]) ?? CookbookStatus.defaultInbox
        recipeCount = i(["recipeCount", "recipe_count", "total"])
        lastEmailAt = s(["lastEmailAt", "last_email_at", "lastReceivedAt", "last_received_at"])
        lastEmailStatus = s(["lastEmailStatus", "last_email_status", "lastStatus", "last_status"])
        lastEmailSubject = s(["lastEmailSubject", "last_email_subject"])
        pendingImports = i(["pendingImports", "pending_imports", "pending"])
        failedImports = i(["failedImports", "failed_imports", "failed"])
    }
}

/// Outcome of a URL import, mapped from the HTTP status + body.
enum RecipeImportResult: Equatable {
    case imported(Recipe)           // 200/201 with a recipe
    case duplicate(Recipe?, String) // 409 — already in the cookbook
    case queued(String)             // 202 — server will parse it shortly
    case failed(String)             // 4xx/5xx with a human message

    static let queuedCopy = "Import started — the recipe will appear in your cookbook shortly."

    static func map(status: Int, data: Data) -> RecipeImportResult {
        let msg = (try? JSONDecoder().decode(CookbookMessage.self, from: data))?.text
        let recipe = (try? JSONDecoder().decode(RecipeEnvelope.self, from: data))?.recipe
        switch status {
        case 200, 201:
            if let r = recipe { return .imported(r) }
            return .queued(msg ?? queuedCopy)
        case 202:
            return .queued(msg ?? queuedCopy)
        case 409:
            return .duplicate(recipe, msg ?? "That recipe is already in your cookbook.")
        case 400, 422:
            return .failed(msg ?? "Couldn\u{2019}t read a recipe from that page.")
        case 403, 404:
            return .failed(msg ?? "The cookbook isn\u{2019}t available for your account.")
        default:
            return .failed(msg ?? "Import failed (\(status)). Try again later.")
        }
    }
}

/// {error} / {message} body.
struct CookbookMessage: Decodable {
    let text: String?
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CookbookKey.self)
        text = c.flexString(["error", "message", "detail"])
    }
}

/// PATCH body — only non-nil fields are sent. Source URL/name are NOT
/// editable: provenance is server-owned.
struct RecipePatch: Encodable, Equatable {
    var title: String?
    var description: String?
    var ingredients: [String]?
    var instructions: [String]?
    var servings: String?
    var prepMinutes: Int?
    var cookMinutes: Int?
    var totalMinutes: Int?

    var isEmpty: Bool { self == RecipePatch() }

    /// Diff an edited copy against the original.
    static func diff(original o: Recipe, edited e: Recipe) -> RecipePatch {
        var p = RecipePatch()
        if e.title != o.title { p.title = e.title }
        if (e.description ?? "") != (o.description ?? "") { p.description = e.description ?? "" }
        if e.ingredients != o.ingredients { p.ingredients = e.ingredients }
        if e.instructions != o.instructions { p.instructions = e.instructions }
        if (e.servings ?? "") != (o.servings ?? "") { p.servings = e.servings ?? "" }
        if e.prepMinutes != o.prepMinutes { p.prepMinutes = e.prepMinutes }
        if e.cookMinutes != o.cookMinutes { p.cookMinutes = e.cookMinutes }
        if e.totalMinutes != o.totalMinutes { p.totalMinutes = e.totalMinutes }
        return p
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CookbookKey.self)
        try c.encodeIfPresent(title, forKey: CookbookKey("title"))
        try c.encodeIfPresent(description, forKey: CookbookKey("description"))
        try c.encodeIfPresent(ingredients, forKey: CookbookKey("ingredients"))
        try c.encodeIfPresent(instructions, forKey: CookbookKey("instructions"))
        try c.encodeIfPresent(servings, forKey: CookbookKey("servings"))
        try c.encodeIfPresent(prepMinutes, forKey: CookbookKey("prepMinutes"))
        try c.encodeIfPresent(cookMinutes, forKey: CookbookKey("cookMinutes"))
        try c.encodeIfPresent(totalMinutes, forKey: CookbookKey("totalMinutes"))
    }
}

// MARK: Import form URL handling

enum RecipeURLInput {
    /// Pull the first http(s) URL out of pasted/shared text ("Check this out
    /// https://site.com/x"), or accept a bare "site.com/x". nil = not a URL.
    static func normalize(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(text.startIndex..., in: text)
            for m in detector.matches(in: text, options: [], range: range) {
                guard let u = m.url, let scheme = u.scheme?.lowercased() else { continue }
                guard scheme == "http" || scheme == "https", u.host != nil else { continue }
                // Schemeless "site.com/x" is detected as http:// — prefer https.
                let typed = Range(m.range, in: text).map { text[$0].lowercased() } ?? ""
                if !typed.hasPrefix("http"), u.absoluteString.hasPrefix("http://") {
                    return "https://" + u.absoluteString.dropFirst("http://".count)
                }
                return u.absoluteString
            }
        }
        // Bare domain without scheme and no spaces.
        if !text.contains(" "), text.contains("."), !text.contains("@"),
           let u = URL(string: "https://" + text), let h = u.host, h.contains(".") {
            return u.absoluteString
        }
        return nil
    }
}

// MARK: Lenient decoding helpers

struct CookbookKey: CodingKey {
    var stringValue: String
    var intValue: Int?
    init(_ s: String) { stringValue = s }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
}

struct CookbookSkipValue: Decodable { init(from decoder: Decoder) throws {} }

/// Ingredient/instruction element: a string, or an object with text/name
/// (schema.org HowToStep / HowToSection with itemListElement).
struct CookbookFlexLine: Decodable {
    let lines: [String]
    init(from decoder: Decoder) throws {
        if let s = try? decoder.singleValueContainer().decode(String.self) { lines = [s]; return }
        let c = try decoder.container(keyedBy: CookbookKey.self)
        if var nested = try? c.nestedUnkeyedContainer(forKey: CookbookKey("itemListElement")) {
            var out: [String] = []
            if let name = c.flexString(["name"]) { out.append(name.uppercased()) }
            while !nested.isAtEnd {
                if let l = try? nested.decode(CookbookFlexLine.self) { out += l.lines }
                else { _ = try? nested.decode(CookbookSkipValue.self) }
            }
            lines = out
            return
        }
        if let t = c.flexString(["text", "original", "raw", "display", "line", "name"]) { lines = [t]; return }
        // {quantity, unit, item}
        let parts = [c.flexString(["quantity", "amount", "qty"]), c.flexString(["unit"]), c.flexString(["item", "ingredient", "food"])]
            .compactMap { $0 }
        lines = parts.isEmpty ? [] : [parts.joined(separator: " ")]
    }
}

extension KeyedDecodingContainer where Key == CookbookKey {
    func flexString(_ keys: [String]) -> String? {
        for k in keys {
            let key = CookbookKey(k)
            guard contains(key), (try? decodeNil(forKey: key)) == false else { continue }
            if let s = try? decode(String.self, forKey: key) {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { return t } else { continue }
            }
            if let i = try? decode(Int.self, forKey: key) { return String(i) }
            if let d = try? decode(Double.self, forKey: key) { return String(d) }
            // schema.org image/publisher objects: {url} / {name}
            if let o = try? nestedContainer(keyedBy: CookbookKey.self, forKey: key),
               let s = o.flexString(["url", "name", "text"]) { return s }
            // ["https://img1", ...] → first
            if let arr = try? decode([String].self, forKey: key), let f = arr.first(where: { !$0.isEmpty }) { return f }
        }
        return nil
    }

    func flexInt(_ keys: [String]) -> Int? {
        for k in keys {
            let key = CookbookKey(k)
            guard contains(key) else { continue }
            if let i = try? decode(Int.self, forKey: key) { return i }
            if let d = try? decode(Double.self, forKey: key) { return Int(d) }
            if let s = try? decode(String.self, forKey: key), let i = Int(s.trimmingCharacters(in: .whitespaces)) { return i }
        }
        return nil
    }

    func flexBool(_ keys: [String]) -> Bool? {
        for k in keys {
            let key = CookbookKey(k)
            guard contains(key) else { continue }
            if let b = try? decode(Bool.self, forKey: key) { return b }
            if let i = try? decode(Int.self, forKey: key) { return i != 0 }
            if let s = try? decode(String.self, forKey: key) { return ["1", "true", "yes"].contains(s.lowercased()) }
        }
        return nil
    }

    /// Minutes from an int, a numeric string, or an ISO-8601 duration.
    func flexMinutes(_ keys: [String]) -> Int? {
        for k in keys {
            let key = CookbookKey(k)
            guard contains(key) else { continue }
            if let i = try? decode(Int.self, forKey: key) { return i }
            if let d = try? decode(Double.self, forKey: key) { return Int(d.rounded()) }
            if let s = try? decode(String.self, forKey: key) {
                let t = s.trimmingCharacters(in: .whitespaces)
                if let i = Int(t) { return i }
                if let m = Recipe.parseISODuration(t) { return m }
            }
        }
        return nil
    }

    /// Array of lines from: [String], [{text}], HowToSection, or one
    /// newline-separated string. Blank lines dropped, whitespace trimmed.
    func flexLines(_ keys: [String]) -> [String] {
        for k in keys {
            let key = CookbookKey(k)
            guard contains(key) else { continue }
            var raw: [String]? = nil
            if var arr = try? nestedUnkeyedContainer(forKey: key) {
                var out: [String] = []
                while !arr.isAtEnd {
                    if let l = try? arr.decode(CookbookFlexLine.self) { out += l.lines }
                    else { _ = try? arr.decode(CookbookSkipValue.self) }
                }
                raw = out
            } else if let s = try? decode(String.self, forKey: key) {
                raw = s.components(separatedBy: .newlines)
            }
            if let r = raw {
                let cleaned = r.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                if !cleaned.isEmpty { return cleaned }
            }
        }
        return []
    }
}
