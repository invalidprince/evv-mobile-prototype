import SwiftUI

// Unity AI (2027-01-01) — native rendering of GFM pipe tables. Raw pipes never
// reach the screen: 2-column tables become a "metric rows" card, 3+ columns
// become one compact card per row (first column = title, the rest as
// label/value pairs in a 2-column grid).

struct UnityTableView: View {
    let headers: [String]
    let rows: [[String]]

    static let collapsedRowLimit = 12
    @State private var expanded = false

    private var visibleRows: [[String]] {
        (expanded || rows.count <= Self.collapsedRowLimit) ? rows : Array(rows.prefix(Self.collapsedRowLimit))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if headers.count <= 2 {
                UnityMetricRowsCard(headers: headers, rows: visibleRows)
            } else {
                ForEach(Array(visibleRows.enumerated()), id: \.offset) { _, row in
                    UnityTableRowCard(headers: headers, row: row)
                }
            }
            if rows.count > Self.collapsedRowLimit {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
                } label: {
                    Label(expanded ? "Show fewer rows" : "Show all \(rows.count) rows",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold))
                }
                .foregroundColor(Theme.primary)
                .accessibilityIdentifier("unity.table.showAll")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("unity.table")
    }
}

/// Card chrome shared by table cards (Theme card background, rounded 12, hairline
/// border so it still reads as a card when nested inside an assistant bubble).
private struct UnityTableCardChrome: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.secondary.opacity(0.22), lineWidth: 0.5))
    }
}

struct UnityMetricRowsCard: View {
    let headers: [String]
    let rows: [[String]]

    private func cell(_ row: [String], _ i: Int) -> String { i < row.count ? row[i] : "" }
    private var showHeader: Bool { headers.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }

    var body: some View {
        VStack(spacing: 0) {
            if showHeader {
                HStack {
                    Text(UnityMarkdown.inline(cell(headers, 0)))
                    Spacer(minLength: 8)
                    if headers.count > 1 { Text(UnityMarkdown.inline(cell(headers, 1))) }
                }
                .font(.caption2.weight(.semibold))
                .foregroundColor(.secondary)
                .textCase(.uppercase)
                .padding(.vertical, 6)
                Divider()
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                let value = cell(row, 1)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(UnityMarkdown.inline(cell(row, 0)))
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Text(value.isEmpty ? AttributedString("—") : UnityMarkdown.inline(value))
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 8)
                if idx < rows.count - 1 { Divider() }
            }
        }
        .modifier(UnityTableCardChrome())
    }
}

struct UnityTableRowCard: View {
    let headers: [String]
    let row: [String]

    private func cell(_ i: Int) -> String { i < row.count ? row[i] : "" }

    /// (label, value) pairs for columns 2…n, chunked into rows of two.
    private var pairRows: [[(String, String)]] {
        let pairs = (1..<max(headers.count, 1)).map { (headers[$0], cell($0)) }
        return stride(from: 0, to: pairs.count, by: 2).map { Array(pairs[$0..<min($0 + 2, pairs.count)]) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(cell(0).isEmpty ? AttributedString("—") : UnityMarkdown.inline(cell(0)))
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(pairRows.enumerated()), id: \.offset) { _, pr in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(pr.enumerated()), id: \.offset) { _, pair in
                        pairView(label: pair.0, value: pair.1)
                    }
                    if pr.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
            }
        }
        .padding(.vertical, 4)
        .modifier(UnityTableCardChrome())
    }

    private func pairView(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(UnityMarkdown.inline(label))
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(value.isEmpty ? AttributedString("—") : UnityMarkdown.inline(value))
                .font(.body)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Assistant message (answer + Details drawer)

/// Renders an assistant message: only the answer in the bubble; the server's
/// audit tail (Plan / What I did / Sources) goes behind a "Details" chip.
///
/// The chip sits just below the bubble (outside its text-selection region) and
/// the sheet is presented by the transcript via `onDetails` — a `.sheet` inside
/// a LazyVStack cell re-evaluates during scrolling and pegged the CPU.
/// `onDetails == nil` (previews) falls back to a local sheet.
struct UnityAssistantMessageView: View {
    let text: String
    var onDetails: ((String) -> Void)? = nil
    @State private var localDetails: UnityDetailsPayload?

    var body: some View {
        let parts = UnityAnswerSplit.split(text)
        VStack(alignment: .leading, spacing: 4) {
            UnityBubble(role: "assistant") {
                UnityMarkdownView(text: parts.answer)
            }
            if !parts.details.isEmpty {
                UnityDetailsChip {
                    if let onDetails = onDetails { onDetails(parts.details) }
                    else { localDetails = UnityDetailsPayload(text: parts.details) }
                }
                .padding(.leading, 6)
            }
        }
        .background(localSheetHost)
    }

    @ViewBuilder private var localSheetHost: some View {
        if onDetails == nil {
            Color.clear.sheet(item: $localDetails) { UnityDetailsSheet(details: $0.text) }
        }
    }
}

struct UnityDetailsPayload: Identifiable, Equatable {
    let text: String
    var id: String { text }
}

struct UnityDetailsChip: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Details", systemImage: "info.circle")
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.primary.opacity(0.12))
                .foregroundColor(Theme.primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Details: how I got this")
        .accessibilityIdentifier("unity.details.chip")
    }
}

struct UnityDetailsSheet: View {
    let details: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            ScrollView {
                UnityMarkdownView(text: details)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            .background(Theme.screenBackground.ignoresSafeArea())
            .navigationTitle("How I got this")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .navigationViewStyle(.stack)
        .accessibilityIdentifier("unity.details.sheet")
    }
}
