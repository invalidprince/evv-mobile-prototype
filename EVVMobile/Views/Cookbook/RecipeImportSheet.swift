import SwiftUI

// MARK: - Import a recipe by URL (online-only, never queued)

struct RecipeImportSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    let inboxAddress: String
    var onImported: (Recipe) -> Void

    @State private var text = ""
    @State private var busy = false
    @State private var message: String?
    @State private var messageIsError = false
    @State private var duplicate: Recipe?

    private var normalized: String? { RecipeURLInput.normalize(text) }
    private var online: Bool { appState.effectivelyOnline }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Recipe link"),
                        footer: Text("Paste a link to any recipe page. The original source and link are always kept with the recipe.")) {
                    TextField("https://", text: $text)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .accessibilityIdentifier("cookbook.import.url")
                    Button {
                        if let s = UIPasteboard.general.string { text = s }
                    } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    if !text.isEmpty, let n = normalized, n != text.trimmingCharacters(in: .whitespacesAndNewlines) {
                        Text("Will import: \(n)").font(.caption).foregroundColor(.secondary)
                    } else if !text.isEmpty && normalized == nil {
                        Text("That doesn\u{2019}t look like a web link.").font(.caption).foregroundColor(Theme.danger)
                    }
                }

                if let msg = message {
                    Section {
                        Label(msg, systemImage: messageIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundColor(messageIsError ? Theme.danger : Theme.success)
                            .accessibilityIdentifier("cookbook.import.message")
                        if let dup = duplicate {
                            Button("Open the saved recipe") {
                                onImported(dup)
                                dismiss()
                            }
                        }
                    }
                }

                Section {
                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if busy { ProgressView() } else { Text("Import Recipe").font(.headline) }
                            Spacer()
                        }
                    }
                    .disabled(busy || normalized == nil || !online)
                    .accessibilityIdentifier("cookbook.import.submit")
                    if !online {
                        Text("Connect to the internet to import a recipe.")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }

                Section(header: Text("Or by email")) {
                    Text("Forward any recipe link to \(inboxAddress) and it lands here automatically.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Add Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func submit() {
        guard let url = normalized else { return }
        busy = true
        message = nil
        duplicate = nil
        Task {
            defer { busy = false }
            do {
                switch try await CookbookAPI.shared.importRecipe(url: url) {
                case .imported(let r):
                    onImported(r)
                    dismiss()
                case .duplicate(let r, let msg):
                    message = msg; messageIsError = false; duplicate = r
                case .queued(let msg):
                    message = msg; messageIsError = false; text = ""
                case .failed(let msg):
                    message = msg; messageIsError = true
                }
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                messageIsError = true
            }
        }
    }
}

// MARK: - Edit (title, description, times, servings, ingredients, steps)
//
// Source URL / publisher are deliberately NOT editable — provenance is
// server-owned and always shown.

struct RecipeEditSheet: View {
    @Environment(\.dismiss) private var dismiss
    let original: Recipe
    var onSaved: (Recipe) -> Void

    @State private var title: String
    @State private var description: String
    @State private var servings: String
    @State private var prep: String
    @State private var cook: String
    @State private var total: String
    @State private var ingredients: String
    @State private var instructions: String
    @State private var busy = false
    @State private var error: String?

    init(original: Recipe, onSaved: @escaping (Recipe) -> Void) {
        self.original = original
        self.onSaved = onSaved
        _title = State(initialValue: original.title)
        _description = State(initialValue: original.description ?? "")
        _servings = State(initialValue: original.servings ?? "")
        _prep = State(initialValue: original.prepMinutes.map(String.init) ?? "")
        _cook = State(initialValue: original.cookMinutes.map(String.init) ?? "")
        _total = State(initialValue: original.totalMinutes.map(String.init) ?? "")
        _ingredients = State(initialValue: original.ingredients.joined(separator: "\n"))
        _instructions = State(initialValue: original.instructions.joined(separator: "\n"))
    }

    /// The edited copy (pure; RecipePatch.diff turns it into the PATCH body).
    var edited: Recipe {
        var r = original
        r.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let d = description.trimmingCharacters(in: .whitespacesAndNewlines)
        r.description = d.isEmpty ? nil : d
        let s = servings.trimmingCharacters(in: .whitespacesAndNewlines)
        r.servings = s.isEmpty ? nil : s
        r.prepMinutes = Int(prep.trimmingCharacters(in: .whitespaces))
        r.cookMinutes = Int(cook.trimmingCharacters(in: .whitespaces))
        r.totalMinutes = Int(total.trimmingCharacters(in: .whitespaces))
        r.ingredients = Self.lines(ingredients)
        r.instructions = Self.lines(instructions)
        return r
    }

    static func lines(_ s: String) -> [String] {
        s.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Title")) {
                    TextField("Title", text: $title)
                }
                Section(header: Text("Description")) {
                    TextEditor(text: $description).frame(minHeight: 70)
                }
                Section(header: Text("Time (minutes) & servings")) {
                    HStack { Text("Prep"); Spacer(); TextField("min", text: $prep).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    HStack { Text("Cook"); Spacer(); TextField("min", text: $cook).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    HStack { Text("Total"); Spacer(); TextField("min", text: $total).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    HStack { Text("Servings"); Spacer(); TextField("e.g. 4", text: $servings).multilineTextAlignment(.trailing) }
                }
                Section(header: Text("Ingredients"), footer: Text("One per line.")) {
                    TextEditor(text: $ingredients).frame(minHeight: 140)
                }
                Section(header: Text("Instructions"), footer: Text("One step per line.")) {
                    TextEditor(text: $instructions).frame(minHeight: 180)
                }
                Section(header: Text("Source")) {
                    RecipeSourceBlock(recipe: original)
                }
                if let e = error {
                    Section { Text(e).foregroundColor(Theme.danger).font(.footnote) }
                }
            }
            .navigationTitle("Edit Recipe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Save", action: save)
                            .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        let next = edited
        let patch = RecipePatch.diff(original: original, edited: next)
        guard !patch.isEmpty else { dismiss(); return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let saved = try await CookbookAPI.shared.update(id: original.id, patch: patch) ?? next
                onSaved(saved)
                dismiss()
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}
