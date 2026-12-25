import Foundation
// Offline unit tests for EVVMobile/Models/CookbookModels.swift (the REAL file
// is compiled alongside this one by check.sh). Exit code != 0 on any failure.

var pass = 0, fail = 0
func check(_ name: String, _ cond: @autoclosure () -> Bool) {
    if cond() { pass += 1; print("  ✓ \(name)") } else { fail += 1; print("  ✗ \(name)") }
}
func data(_ s: String) -> Data { s.data(using: .utf8)! }
func dec<T: Decodable>(_ t: T.Type, _ s: String) -> T? { try? JSONDecoder().decode(t, from: data(s)) }

print("[A] decode — canonical camelCase contract")
let canonical = """
{"recipes":[{"id":17,"title":"Weeknight Chili","description":"Smoky, quick.",
 "ingredients":["1 lb ground beef","2 cans beans"],"instructions":["Brown beef.","Simmer 20 min."],
 "imageUrl":"https://img.example.com/chili.jpg","prepMinutes":10,"cookMinutes":35,"totalMinutes":45,
 "servings":"6","sourceUrl":"https://www.seriouseats.com/weeknight-chili","sourceName":"Serious Eats",
 "fetchedAt":"2026-12-24T18:03:11.250Z","archived":false,"importedVia":"email"}],"total":1}
"""
let list = dec(CookbookListResponse.self, canonical)
check("list decodes", list != nil)
let r0 = list?.recipes.first
check("numeric id → \"17\"", r0?.id == "17")
check("title/description", r0?.title == "Weeknight Chili" && r0?.description == "Smoky, quick.")
check("ingredients + instructions arrays", r0?.ingredients.count == 2 && r0?.instructions == ["Brown beef.", "Simmer 20 min."])
check("times", r0?.prepMinutes == 10 && r0?.cookMinutes == 35 && r0?.totalMinutes == 45)
check("servings + total", r0?.servings == "6" && list?.total == 1)
check("source URL + name kept verbatim", r0?.sourceURL == "https://www.seriouseats.com/weeknight-chili" && r0?.sourceDisplayName == "Serious Eats")
check("sourceLink is a tappable https URL", r0?.sourceLink?.host == "www.seriouseats.com")
check("fetchedAt parses (fractional seconds)", r0?.fetchedDate != nil)
check("imageLink", r0?.imageLink?.absoluteString == "https://img.example.com/chili.jpg")
check("timeSummary", r0?.timeSummary == "Prep 10 min · Cook 35 min · Total 45 min")
check("rowDetail", r0?.rowDetail == "45 min · Serves 6")

print("[B] decode — snake_case / schema.org-ish / bare array")
let snake = """
[{"id":"r-9","name":"Pho","recipe_ingredient":null,"ingredients":"2 qt broth\\n\\n 1 lb noodles \\n","recipeInstructions":[
  {"@type":"HowToSection","name":"Broth","itemListElement":[{"@type":"HowToStep","text":"Char onions."},{"text":"Simmer 3 hours."}]},
  {"@type":"HowToStep","text":"Serve."}],
 "image":{"url":"https://cdn.example.com/pho.png"},"prep_time":"PT20M","cook_time":"PT3H","total_time":"PT3H20M",
 "recipe_yield":4,"source_url":"https://www.example.org/pho","publisher":{"name":"Example Kitchen"},
 "fetched_at":"2026-12-20 14:00:00","archived_at":"2026-12-21T00:00:00Z"},
 {"title":"row without id — dropped"},
 {"id":5,"url":"https://www.bonappetit.com/recipe/x"}]
"""
let l2 = dec(CookbookListResponse.self, snake)
check("bare array decodes, malformed row dropped (not fatal)", l2?.recipes.count == 2 && l2?.droppedRows == 1)
let pho = l2?.recipes.first
check("newline-string ingredients split + trimmed", pho?.ingredients == ["2 qt broth", "1 lb noodles"])
check("HowToSection flattened with header", pho?.instructions == ["BROTH", "Char onions.", "Simmer 3 hours.", "Serve."])
check("ISO-8601 durations → minutes", pho?.prepMinutes == 20 && pho?.cookMinutes == 180 && pho?.totalMinutes == 200)
check("image object {url}", pho?.imageURL == "https://cdn.example.com/pho.png")
check("numeric yield → servings \"4\"", pho?.servings == "4")
check("publisher object {name} → source name", pho?.sourceDisplayName == "Example Kitchen")
check("archived_at ⇒ archived", pho?.archived == true)
check("space-separated timestamp parses", pho?.fetchedDate != nil)
let bare = l2?.recipes.last
check("no title → host as title; host as source name (www. stripped)", bare?.title == "bonappetit.com" && bare?.sourceDisplayName == "bonappetit.com")
check("empty ingredients ok", bare?.ingredients == [] && bare?.instructions == [])

print("[C] envelopes + status")
check("{recipe:{...}} envelope", dec(RecipeEnvelope.self, #"{"recipe":{"id":1,"title":"A","sourceUrl":"https://a.com/x"}}"#)?.recipe.title == "A")
check("bare recipe envelope", dec(RecipeEnvelope.self, #"{"id":2,"title":"B"}"#)?.recipe.id == "2")
let st = dec(CookbookStatus.self, #"{"enabled":true,"inbox":{"address":"focus_claw+recipes@fbhi.net","lastReceivedAt":"2026-12-25T15:00:00Z","lastStatus":"imported"},"recipeCount":"12","pendingImports":1}"#)
check("status nested inbox + string count", st?.inboxAddress == "focus_claw+recipes@fbhi.net" && st?.recipeCount == 12 && st?.lastEmailStatus == "imported" && st?.pendingImports == 1)
check("status defaults inbox address", dec(CookbookStatus.self, "{}")?.inboxAddress == "focus_claw+recipes@fbhi.net")
check("status enabled:false honoured", dec(CookbookStatus.self, #"{"enabled":false}"#)?.enabled == false)

print("[D] import result mapping")
let rcp = #"{"recipe":{"id":3,"title":"Soup","sourceUrl":"https://s.com/soup"}}"#
if case .imported(let r) = RecipeImportResult.map(status: 201, data: data(rcp)) { check("201 + recipe → imported", r.id == "3") } else { check("201 + recipe → imported", false) }
check("202 → queued (server copy)", RecipeImportResult.map(status: 202, data: data(#"{"status":"queued","message":"Fetching…"}"#)) == .queued("Fetching…"))
check("200 without recipe → queued (default copy)", RecipeImportResult.map(status: 200, data: data(#"{"ok":true}"#)) == .queued(RecipeImportResult.queuedCopy))
if case .duplicate(let r, _) = RecipeImportResult.map(status: 409, data: data(rcp)) { check("409 → duplicate carrying existing recipe", r?.id == "3") } else { check("409 → duplicate", false) }
check("422 → failed with server error text", RecipeImportResult.map(status: 422, data: data(#"{"error":"No recipe found on that page"}"#)) == .failed("No recipe found on that page"))
if case .failed = RecipeImportResult.map(status: 500, data: Data()) { check("500 empty body → failed", true) } else { check("500 → failed", false) }

print("[E] request building (contract paths)")
let b = CookbookRequestBuilder(baseURL: "https://x.test/api")
let lr = b.list(query: "  chili beans ")
check("GET /api/me/cookbook/recipes?q=…&limit&offset", lr.httpMethod == "GET" && lr.url?.path == "/api/me/cookbook/recipes" && (lr.url?.query ?? "").contains("q=chili%20beans") && (lr.url?.query ?? "").contains("limit=200"))
check("archived=1 only when asked", !(lr.url?.query ?? "").contains("archived") && (b.list(query: nil, archived: true).url?.query ?? "").contains("archived=1"))
check("GET status", b.status().url?.path == "/api/me/cookbook/status")
check("GET detail escapes id", b.detail(id: "a/b").url?.absoluteString == "https://x.test/api/me/cookbook/recipes/a%2Fb")
let ir = b.importURL("https://s.com/soup")
check("POST import {url} JSON", ir.httpMethod == "POST" && ir.url?.path == "/api/me/cookbook/recipes/import" && String(data: ir.httpBody ?? Data(), encoding: .utf8) == #"{"url":"https:\/\/s.com\/soup"}"# && ir.value(forHTTPHeaderField: "Content-Type") == "application/json")
let ar = b.archive(id: "9", archived: true)
check("POST archive {archived:true}", ar.httpMethod == "POST" && ar.url?.path == "/api/me/cookbook/recipes/9/archive" && String(data: ar.httpBody ?? Data(), encoding: .utf8) == #"{"archived":true}"#)

print("[F] edit patch")
let orig = Recipe(id: "1", title: "Old", ingredients: ["a"], instructions: ["x"], servings: "2", sourceURL: "https://s.com/r", sourceName: "S")
var ed = orig; ed.title = "New"; ed.ingredients = ["a", "b"]
let patch = RecipePatch.diff(original: orig, edited: ed)
check("diff carries only changed fields", patch.title == "New" && patch.ingredients == ["a", "b"] && patch.instructions == nil && patch.servings == nil)
let pr = b.update(id: "1", patch: patch)
check("PATCH body never carries source fields", pr.httpMethod == "PATCH" && String(data: pr.httpBody ?? Data(), encoding: .utf8) == #"{"ingredients":["a","b"],"title":"New"}"#)
check("no-op edit → empty patch", RecipePatch.diff(original: orig, edited: orig).isEmpty)

print("[G] import-form URL normalisation")
check("plain https", RecipeURLInput.normalize(" https://www.allrecipes.com/recipe/1/x/ ") == "https://www.allrecipes.com/recipe/1/x/")
check("URL inside shared text", RecipeURLInput.normalize("Try this!! https://cooking.nytimes.com/recipes/123 so good") == "https://cooking.nytimes.com/recipes/123")
check("bare domain gets https://", RecipeURLInput.normalize("smittenkitchen.com/2020/01/soup") == "https://smittenkitchen.com/2020/01/soup")
check("email address rejected", RecipeURLInput.normalize("focus_claw+recipes@fbhi.net") == nil)
check("plain words rejected", RecipeURLInput.normalize("chicken soup") == nil)
check("ftp rejected", RecipeURLInput.normalize("ftp://x.com/a") == nil)

print("[H] display + search")
check("formatMinutes", Recipe.formatMinutes(45) == "45 min" && Recipe.formatMinutes(60) == "1 hr" && Recipe.formatMinutes(95) == "1 hr 35 min")
check("source never empty: name → host → 'Unknown source'", Recipe(id: "z", title: "t").sourceDisplayName == "Unknown source")
check("javascript: source URL is not tappable", Recipe(id: "j", title: "t", sourceURL: "javascript:alert(1)").sourceLink == nil)
check("search matches ingredient + source, all terms", r0?.matches("beef serious") == true && r0?.matches("beef tofu") == false && r0?.matches("") == true)
check("rowDetail falls back to prep+cook", Recipe(id: "p", title: "t", prepMinutes: 5, cookMinutes: 10, servings: "Makes 12 cookies").rowDetail == "15 min · Makes 12 cookies")

print("cookbook tests: \(pass) passed, \(fail) failed")
exit(fail == 0 ? 0 : 1)
