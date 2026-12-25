import SwiftUI

// MARK: - Cookbook (Recipe Inbox + Master Cookbook, 2026-12-25)
//
// Entry: More tab → Cookbook (shown only when GET /me/cookbook/status says
// the feature is on for this account — server-gated, never inferred). The
// five-tab cap is full, so this is a pushed screen, not a tab.
//
// Every row and the detail screen show the ORIGINAL source (publisher + URL).

struct CookbookView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var store = CookbookStore()
    @State private var query = ""
    @State private var showImport = false
    @State private var actionError: String?
    /// Set by the import sheet so a freshly-imported recipe opens directly.
    @State private var openRecipe: Recipe?

    var initialStatus: CookbookStatus? = nil

    private var online: Bool { appState.effectivelyOnline }

    var body: some View {
        List {
            Section {
                CookbookInboxCard(status: store.status ?? initialStatus ?? CookbookStatus(),
                                  isOffline: !online) { showImport = true }
            }

            if let err = store.loadError {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(Theme.danger)
                }
            }

            let rows = store.visible(matching: query)
            Section(header: Text(sectionTitle(count: rows.count))) {
                if !store.hasLoaded && store.isLoading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                        .padding(.vertical, 12)
                } else if rows.isEmpty {
                    emptyState
                } else {
                    ForEach(rows) { recipe in
                        NavigationLink(destination: RecipeDetailView(recipe: recipe, store: store)) {
                            RecipeRow(recipe: recipe)
                        }
                        .swipeActions(edge: .trailing) {
                            Button {
                                Task { actionError = await store.setArchived(recipe, !recipe.archived) }
                            } label: {
                                Label(recipe.archived ? "Restore" : "Archive",
                                      systemImage: recipe.archived ? "tray.and.arrow.up" : "archivebox")
                            }
                            .tint(recipe.archived ? Theme.success : .orange)
                        }
                        .accessibilityIdentifier("cookbook.row.\(recipe.id)")
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(store.showArchived ? "Archived Recipes" : "Cookbook")
        .searchable(text: $query, prompt: "Search recipes, ingredients, sources")
        .onChange(of: query) { store.searchChanged($0) }
        .refreshable { await store.refresh(query: query) }
        .task {
            if !store.hasLoaded {
                if store.status == nil { store.status = initialStatus }
                await store.refresh(query: query)
            }
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button { showImport = true } label: { Label("Add from URL", systemImage: "link.badge.plus") }
                        .disabled(!online)
                    Button {
                        store.showArchived.toggle()
                        Task { await store.refresh(query: query) }
                    } label: {
                        Label(store.showArchived ? "Show Cookbook" : "Show Archived",
                              systemImage: store.showArchived ? "book" : "archivebox")
                    }
                } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
                .accessibilityIdentifier("cookbook.menu")
            }
        }
        .sheet(isPresented: $showImport) {
            RecipeImportSheet(inboxAddress: (store.status ?? initialStatus ?? CookbookStatus()).inboxAddress) { recipe in
                store.upsert(recipe)
                openRecipe = recipe
            }
            .environmentObject(appState)
        }
        .background(
            NavigationLink(isActive: Binding(get: { openRecipe != nil }, set: { if !$0 { openRecipe = nil } })) {
                if let r = openRecipe { RecipeDetailView(recipe: r, store: store) } else { EmptyView() }
            } label: { EmptyView() }
            .hidden()
        )
        .alert("Couldn\u{2019}t update recipe", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "")
        }
    }

    private func sectionTitle(count: Int) -> String {
        let noun = store.showArchived ? "Archived" : "Recipes"
        if !query.isEmpty { return "\(noun) matching \u{201C}\(query)\u{201D} (\(count))" }
        if let t = store.total, !store.showArchived { return "\(noun) (\(t))" }
        return "\(noun) (\(count))"
    }

    @ViewBuilder private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: query.isEmpty ? "book.closed" : "magnifyingglass")
                .font(.largeTitle)
                .foregroundColor(.secondary)
            Text(query.isEmpty
                 ? (store.showArchived ? "No archived recipes." : "No recipes yet.")
                 : "No recipes match \u{201C}\(query)\u{201D}.")
                .font(.headline)
            if query.isEmpty && !store.showArchived {
                Text("Forward a recipe link to the inbox address above, or tap Add from URL.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

// MARK: - Inbox status card

struct CookbookInboxCard: View {
    let status: CookbookStatus
    let isOffline: Bool
    var onAdd: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "tray.and.arrow.down.fill").foregroundColor(Theme.primary)
                Text("Recipe Inbox").font(.headline)
                Spacer()
                if let n = status.recipeCount {
                    StatusBadge(text: "\(n) saved", color: Theme.primary)
                }
            }
            Text("Forward or email any recipe link to:")
                .font(.footnote)
                .foregroundColor(.secondary)
            Button {
                UIPasteboard.general.string = status.inboxAddress
                copied = true
            } label: {
                HStack {
                    Text(status.inboxAddress)
                        .font(.subheadline.monospaced())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer()
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                }
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("cookbook.inboxAddress")

            if let line = lastEmailLine {
                Label(line, systemImage: "envelope")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let p = status.pendingImports, p > 0 {
                Label("\(p) import\(p == 1 ? "" : "s") in progress", systemImage: "hourglass")
                    .font(.caption)
                    .foregroundColor(Theme.warning)
            }
            if let f = status.failedImports, f > 0 {
                Label("\(f) link\(f == 1 ? "" : "s") couldn\u{2019}t be read", systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundColor(Theme.danger)
            }
            Button(action: onAdd) {
                Label("Add from URL", systemImage: "link.badge.plus")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(isOffline)
            .accessibilityIdentifier("cookbook.addFromURL")
            if isOffline {
                Text("Connect to the internet to import a recipe.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private var lastEmailLine: String? {
        guard let at = Recipe.parseTimestamp(status.lastEmailAt) else { return nil }
        let rel = RelativeDateTimeFormatter().localizedString(for: at, relativeTo: Date())
        var s = "Last email \(rel)"
        if let st = status.lastEmailStatus, !st.isEmpty { s += " \u{2014} \(st)" }
        return s
    }
}

// MARK: - Row

struct RecipeRow: View {
    let recipe: Recipe

    var body: some View {
        HStack(spacing: 12) {
            RecipeThumbnail(url: recipe.imageLink, size: 56)
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Label(recipe.sourceDisplayName, systemImage: "link")
                    .font(.caption)
                    .foregroundColor(Theme.primary)
                    .lineLimit(1)
                if let d = recipe.rowDetail {
                    Text(d).font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

struct RecipeThumbnail: View {
    let url: URL?
    var size: CGFloat

    var body: some View {
        Group {
            if let url = url {
                AsyncImage(url: url) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFill()
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private var placeholder: some View {
        ZStack {
            Theme.primary.opacity(0.1)
            Image(systemName: "fork.knife").foregroundColor(Theme.primary)
        }
    }
}
