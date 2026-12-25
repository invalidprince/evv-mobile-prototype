import Foundation

// MARK: - CookbookAPI (Recipe Inbox + Master Cookbook, 2026-12-25)
//
// Small, ISOLATED client for the cookbook routes. It owns request building
// (CookbookRequestBuilder) and response mapping (CookbookModels.swift); the
// only thing it borrows from APIClient is the authenticated round-trip
// (bearer, 401 refresh → sign-out, build stamp, GET transient retry) via
// APIClient.cookbookRoundTrip. Nothing here touches EVV records, AppState or
// the offline queue — cookbook writes are online-only and never queued.
//
// Expected contract: docs/cookbook-check/API_CONTRACT.md.

struct CookbookAPI {
    static let shared = CookbookAPI()

    private var builder: CookbookRequestBuilder { CookbookRequestBuilder(baseURL: APIClient.shared.baseURL) }

    /// nil = the cookbook is not available to this account / server (403 or
    /// 404) — callers hide the entry point instead of erroring.
    func status() async throws -> CookbookStatus? {
        let (data, code) = try await APIClient.shared.cookbookRoundTrip(builder.status())
        if code == 403 || code == 404 { return nil }
        try Self.require200(code, data, fallback: "Couldn\u{2019}t load cookbook status")
        let s: CookbookStatus = try Self.decode(data)
        return s.enabled ? s : nil
    }

    func list(query: String? = nil, archived: Bool = false) async throws -> CookbookListResponse {
        let (data, code) = try await APIClient.shared.cookbookRoundTrip(builder.list(query: query, archived: archived))
        if code == 403 || code == 404 { throw APIError.forbidden("The cookbook isn\u{2019}t available for your account.") }
        try Self.require200(code, data, fallback: "Couldn\u{2019}t load recipes")
        let resp: CookbookListResponse = try Self.decode(data)
        if resp.droppedRows > 0 {
            DiagnosticLogger.shared.logAPI("Cookbook list: dropped \(resp.droppedRows) unreadable recipe row(s)")
        }
        return resp
    }

    func detail(id: String) async throws -> Recipe {
        let (data, code) = try await APIClient.shared.cookbookRoundTrip(builder.detail(id: id))
        if code == 404 { throw APIError.serverError(404, "That recipe no longer exists.") }
        if code == 403 { throw APIError.forbidden("The cookbook isn\u{2019}t available for your account.") }
        try Self.require200(code, data, fallback: "Couldn\u{2019}t load the recipe")
        let env: RecipeEnvelope = try Self.decode(data)
        return env.recipe
    }

    /// POST a URL for the server to fetch + parse. Transport errors throw
    /// (the sheet says so); every HTTP outcome maps to a RecipeImportResult.
    func importRecipe(url: String) async throws -> RecipeImportResult {
        let (data, code) = try await APIClient.shared.cookbookRoundTrip(builder.importURL(url))
        return RecipeImportResult.map(status: code, data: data)
    }

    func update(id: String, patch: RecipePatch) async throws -> Recipe? {
        let (data, code) = try await APIClient.shared.cookbookRoundTrip(builder.update(id: id, patch: patch))
        try Self.require2xx(code, data, fallback: "Couldn\u{2019}t save the recipe")
        return (try? JSONDecoder().decode(RecipeEnvelope.self, from: data))?.recipe
    }

    /// Returns the updated recipe when the server echoes it ({ok:true} → nil).
    func setArchived(id: String, archived: Bool) async throws -> Recipe? {
        let (data, code) = try await APIClient.shared.cookbookRoundTrip(builder.archive(id: id, archived: archived))
        try Self.require2xx(code, data, fallback: archived ? "Couldn\u{2019}t archive the recipe" : "Couldn\u{2019}t restore the recipe")
        return (try? JSONDecoder().decode(RecipeEnvelope.self, from: data))?.recipe
    }

    // MARK: helpers

    private static func message(_ data: Data) -> String? {
        (try? JSONDecoder().decode(CookbookMessage.self, from: data))?.text
    }
    private static func require200(_ code: Int, _ data: Data, fallback: String) throws {
        guard code == 200 else { throw APIError.serverError(code, message(data) ?? fallback) }
    }
    private static func require2xx(_ code: Int, _ data: Data, fallback: String) throws {
        if code == 403 { throw APIError.forbidden(message(data) ?? "The cookbook isn\u{2019}t available for your account.") }
        guard (200..<300).contains(code) else { throw APIError.serverError(code, message(data) ?? fallback) }
    }
    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw APIError.decodingError(error) }
    }
}

// MARK: - CookbookStore (screen state, memory-only)

/// Lives for the life of the Cookbook screen. Memory-only on purpose: nothing
/// is written to LocalCache, so sign-out has nothing to clear.
@MainActor
final class CookbookStore: ObservableObject {
    @Published var status: CookbookStatus?
    @Published var recipes: [Recipe] = []
    @Published var total: Int?
    @Published var isLoading = false
    @Published var loadError: String?
    @Published var showArchived = false
    @Published var hasLoaded = false

    private var searchTask: Task<Void, Never>?
    private var lastServerQuery = ""

    /// Instant local filter over what is loaded (server search refines it).
    func visible(matching query: String) -> [Recipe] {
        recipes.filter { $0.archived == showArchived && $0.matches(query) }
    }

    func refresh(query: String = "") async {
        isLoading = true
        defer { isLoading = false }
        // A status failure never blocks the list; nil keeps the last card.
        async let st = try? CookbookAPI.shared.status()
        do {
            let resp = try await CookbookAPI.shared.list(query: query, archived: showArchived)
            recipes = resp.recipes
            total = resp.total
            lastServerQuery = query
            loadError = nil
        } catch {
            // Keep whatever is already on screen; say why it may be stale.
            loadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        if let s = await st { status = s }
        hasLoaded = true
    }

    /// Debounced server search (350 ms) as the user types.
    func searchChanged(_ query: String) {
        searchTask?.cancel()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q != lastServerQuery else { return }
        searchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await self?.refresh(query: q)
        }
    }

    func upsert(_ recipe: Recipe) {
        if let i = recipes.firstIndex(where: { $0.id == recipe.id }) { recipes[i] = recipe }
        else { recipes.insert(recipe, at: 0) }
    }

    func setArchived(_ recipe: Recipe, _ archived: Bool) async -> String? {
        do {
            var updated = try await CookbookAPI.shared.setArchived(id: recipe.id, archived: archived) ?? recipe
            updated.archived = archived
            upsert(updated)
            return nil
        } catch {
            return (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}
