import SwiftUI

// MARK: - Recipe detail
//
// Source attribution is rendered UNCONDITIONALLY near the top (publisher +
// tappable original URL + fetched date). Opens the full recipe from the
// server on appear; the list row's copy is shown meanwhile / if offline.

struct RecipeDetailView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject var store: CookbookStore
    @State private var recipe: Recipe
    @State private var loading = false
    @State private var loadError: String?
    @State private var showEdit = false
    @State private var actionError: String?

    init(recipe: Recipe, store: CookbookStore) {
        _recipe = State(initialValue: recipe)
        self.store = store
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let img = recipe.imageLink {
                    AsyncImage(url: img) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        } else {
                            Theme.primary.opacity(0.08)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                    .clipped()
                    .cornerRadius(14)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(recipe.title)
                        .font(.title2.weight(.bold))
                        .accessibilityIdentifier("recipe.title")
                    if recipe.archived {
                        StatusBadge(text: "Archived", color: .orange)
                    }
                }

                RecipeSourceBlock(recipe: recipe)

                if let desc = recipe.description, !desc.isEmpty {
                    Text(desc).font(.body).foregroundColor(.secondary)
                }

                if recipe.timeSummary != nil || (recipe.servings?.isEmpty == false) {
                    VStack(alignment: .leading, spacing: 6) {
                        if let t = recipe.timeSummary {
                            Label(t, systemImage: "clock")
                        }
                        if let s = recipe.servings, !s.isEmpty {
                            Label(Int(s) != nil ? "Serves \(s)" : s, systemImage: "person.2")
                        }
                    }
                    .font(.subheadline)
                }

                if loading && recipe.ingredients.isEmpty && recipe.instructions.isEmpty {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if let err = loadError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(Theme.danger)
                }

                if !recipe.ingredients.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ingredients").font(.headline)
                        ForEach(Array(recipe.ingredients.enumerated()), id: \.offset) { _, line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\u{2022}").foregroundColor(Theme.primary)
                                Text(line).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
                }

                if !recipe.instructions.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Instructions").font(.headline)
                        ForEach(Array(recipe.instructions.enumerated()), id: \.offset) { i, step in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text("\(i + 1).")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundColor(Theme.primary)
                                    .frame(minWidth: 22, alignment: .trailing)
                                Text(step).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle()
                }

                if !loading && recipe.ingredients.isEmpty && recipe.instructions.isEmpty && loadError == nil {
                    Text("No ingredients or steps were parsed from this page \u{2014} open the original recipe above.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .padding()
            .textSelection(.enabled)
        }
        .background(Theme.screenBackground.ignoresSafeArea())
        .navigationTitle("Recipe")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showEdit = true } label: { Label("Edit", systemImage: "pencil") }
                        .disabled(!appState.effectivelyOnline)
                    Button {
                        Task {
                            let target = !recipe.archived
                            actionError = await store.setArchived(recipe, target)
                            if actionError == nil { recipe.archived = target }
                        }
                    } label: {
                        Label(recipe.archived ? "Restore to Cookbook" : "Archive",
                              systemImage: recipe.archived ? "tray.and.arrow.up" : "archivebox")
                    }
                    .disabled(!appState.effectivelyOnline)
                    if let link = recipe.sourceLink {
                        Link(destination: link) { Label("Open Original", systemImage: "safari") }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityIdentifier("recipe.menu")
            }
        }
        .sheet(isPresented: $showEdit) {
            RecipeEditSheet(original: recipe) { saved in
                recipe = saved
                store.upsert(saved)
            }
        }
        .alert("Couldn\u{2019}t update recipe", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
        .task { await load() }
    }

    private func load() async {
        guard appState.effectivelyOnline else { return }
        loading = true
        defer { loading = false }
        do {
            let full = try await CookbookAPI.shared.detail(id: recipe.id)
            recipe = full
            store.upsert(full)
            loadError = nil
        } catch {
            loadError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// "From Serious Eats · seriouseats.com/…" — always rendered.
struct RecipeSourceBlock: View {
    let recipe: Recipe

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ORIGINAL RECIPE")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.secondary)
            if let link = recipe.sourceLink {
                Link(destination: link) {
                    HStack(spacing: 6) {
                        Image(systemName: "safari")
                        Text(recipe.sourceDisplayName).font(.subheadline.weight(.semibold))
                        Image(systemName: "arrow.up.right").font(.caption)
                    }
                }
                .accessibilityIdentifier("recipe.sourceLink")
                Text(link.absoluteString)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            } else {
                Text(recipe.sourceDisplayName).font(.subheadline.weight(.semibold))
                if let raw = recipe.sourceURL, !raw.isEmpty {
                    Text(raw).font(.caption).foregroundColor(.secondary)
                }
            }
            if let d = recipe.fetchedDate {
                Text("Saved \(d.formatted(date: .abbreviated, time: .shortened))\(viaSuffix)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.primary.opacity(0.07))
        .cornerRadius(10)
    }

    private var viaSuffix: String {
        switch recipe.importedVia?.lowercased() {
        case "email": return " from the recipe inbox"
        case "app": return " from the app"
        case "web": return " from the dashboard"
        default: return ""
        }
    }
}
