# Cookbook (Recipe Inbox + Master Cookbook) — mobile API contract the iOS app expects

iOS lane, 2026-12-25. Source of truth for paths: EVVMobile/Models/CookbookModels.swift
(CookbookEndpoints — change paths there only). All routes are relative to the app's API
base (…/api), use the normal mobile bearer token (Authorization: Bearer <jwt>), and get the
standard 401 → refresh → sign-out handling. Cookbook calls are online-only (never queued).

## Gate / permissions
- GET /api/me/cookbook/status decides whether the More → **Cookbook** row exists at all.
  200 with enabled != false → row shown. 403 / 404 (route missing on older servers) /
  {"enabled": false} → row hidden. The SERVER is the permission authority (e.g. Nick-only
  or a role permission); the app never infers it.

## Recipe object (camelCase preferred; decoder also accepts the snake_case aliases shown)
| field | type | aliases accepted |
|---|---|---|
| id (required) | string or int | recipeId, recipe_id |
| title | string | name (fallback: source host) |
| description | string? | summary |
| ingredients | [string] | also [{text}], newline-joined string; recipeIngredient, ingredient_lines |
| instructions | [string] | also [{text}], schema.org HowToSection/HowToStep, newline string; recipeInstructions, steps, directions |
| imageUrl | string? | imageURL, image_url, image (string, {url} or [string]) |
| prepMinutes / cookMinutes / totalMinutes | int? | *_minutes, prepTime/prep_time etc. (int, "15", or ISO-8601 "PT1H30M") |
| servings | string? | yield, recipeYield, recipe_yield (int ok) |
| sourceUrl | string — ALWAYS present for imported recipes | sourceURL, source_url, url, originalUrl |
| sourceName | string? (publisher/site) | source_name, publisher (string or {name}), siteName |
| fetchedAt | ISO-8601 timestamp | fetched_at, importedAt, createdAt |
| archived | bool | isArchived, archivedAt (non-null ⇒ archived) |
| importedVia | "email" \| "app" \| "web" (optional) | imported_via, via |
| tags | [string]? (optional) | keywords |

The app shows sourceName (fallback: URL host) + the tappable sourceUrl + fetchedAt on every
recipe; source fields are never sent in edits.

## Endpoints
1. **GET /api/me/cookbook/status** → 200
   {"enabled":true,"inboxAddress":"focus_claw+recipes@fbhi.net","recipeCount":42,
    "lastEmailAt":"2026-12-25T15:00:00Z","lastEmailStatus":"imported","lastEmailSubject":"Fwd: chili",
    "pendingImports":0,"failedImports":1}
   (a nested "inbox":{address,lastReceivedAt,lastStatus,…} object is also accepted; inboxAddress defaults to focus_claw+recipes@fbhi.net)
2. **GET /api/me/cookbook/recipes?q=<text>&limit=200&offset=0[&archived=1]** → 200
   {"recipes":[Recipe…],"total":42}. q searches title/description/ingredients/source server-side;
   archived=1 returns ONLY archived recipes (default: only active). Rows may be summaries
   (ingredients/instructions may be omitted in lists). A bare array is also accepted.
3. **GET /api/me/cookbook/recipes/:id** → 200 {"recipe":Recipe} (bare Recipe ok); 404 if gone.
4. **POST /api/me/cookbook/recipes/import** body {"url":"https://…"} →
   - 201/200 {"recipe":Recipe} — parsed synchronously (app opens it)
   - 202 {"status":"queued","message":"…"} — parsed asynchronously (app shows message)
   - 409 {"error":"Already in your cookbook","recipe":Recipe} — duplicate (app offers "Open the saved recipe")
   - 422/400 {"error":"No recipe found on that page"} — shown verbatim
   Client timeout 45 s.
5. **PATCH /api/me/cookbook/recipes/:id** body = only changed fields among
   title, description, ingredients ([string]), instructions ([string]), servings (string),
   prepMinutes, cookMinutes, totalMinutes (int) → 200 {"recipe":Recipe} (or {ok:true}).
6. **POST /api/me/cookbook/recipes/:id/archive** body {"archived":true|false} → 200 {"recipe":Recipe} (or {ok:true}).

Errors: JSON {"error":"…"} (or {"message":"…"}) — the text is shown to the user for 4xx.
