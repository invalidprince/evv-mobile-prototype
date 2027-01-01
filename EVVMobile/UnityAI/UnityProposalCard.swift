import SwiftUI

// Unity AI (2027-01-01) — server-driven action card. The server decides whether
// an action needs confirmation (class != W1 / escalated), mints the single-use
// nonce on GET /ai/proposals/:id, and executes ONLY on POST confirm with that
// nonce. The phone renders the preview the server sent and relays the tap.

struct UnityProposalCard: View {
    let proposal: UAProposal
    let busy: Bool
    let onConfirm: () -> Void
    let onReject: () -> Void
    let onUndo: () -> Void

    private var statusLabel: (String, Color, String) {
        switch proposal.status {
        case "pending": return ("Needs your OK", Theme.warning, "hand.tap.fill")
        case "confirmed", "executing": return ("Running…", Theme.primary, "gearshape.2.fill")
        case "executed": return ("Done", Theme.success, "checkmark.seal.fill")
        case "failed": return ("Failed", Theme.danger, "xmark.octagon.fill")
        case "rejected": return ("Declined", .secondary, "hand.raised.fill")
        case "expired": return ("Expired", .secondary, "clock.badge.xmark")
        case "undone": return ("Undone", .secondary, "arrow.uturn.backward.circle.fill")
        default: return (proposal.status.capitalized, .secondary, "circle")
        }
    }

    private var canUndo: Bool {
        guard proposal.status == "executed", let until = proposal.undo_until, let d = UnityDates.parse(until) else { return false }
        return d > Date()
    }

    var body: some View {
        let (label, tint, symbol) = statusLabel
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: symbol).foregroundColor(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(proposal.title).font(.subheadline.bold())
                    Text(label).font(.caption).foregroundColor(tint)
                }
                Spacer()
                if let cls = proposal.`class` {
                    Text(cls).font(.caption2.weight(.bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15)).clipShape(Capsule())
                        .foregroundColor(.secondary)
                }
            }

            if let summary = proposal.preview?.summary, !summary.isEmpty {
                Text(UnityMarkdown.inline(summary)).font(.footnote)
            }

            let pairs = proposal.preview?.fieldPairs ?? []
            if !pairs.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(pairs.enumerated()), id: \.offset) { _, kv in
                        HStack(alignment: .top, spacing: 6) {
                            Text(kv.0).font(.caption).foregroundColor(.secondary).frame(minWidth: 70, alignment: .leading)
                            if let url = UnityLinks.webURL(kv.1) {
                                Link(destination: url) {
                                    Text(UnityLinks.display(url)).font(.caption).foregroundColor(Theme.primary).underline().lineLimit(1)
                                }
                                .accessibilityIdentifier("unity.proposal.fieldLink")
                            } else {
                                Text(kv.1).font(.caption)
                            }
                        }
                    }
                }
            }

            if let diff = proposal.preview?.diff, !diff.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(diff.enumerated()), id: \.offset) { _, d in
                        HStack(alignment: .top, spacing: 6) {
                            Text(d.field ?? "").font(.caption).foregroundColor(.secondary).frame(minWidth: 70, alignment: .leading)
                            Text(d.from?.displayText ?? "—").font(.caption).strikethrough().foregroundColor(.secondary)
                            Image(systemName: "arrow.right").font(.caption2).foregroundColor(.secondary)
                            Text(d.to?.displayText ?? "—").font(.caption.weight(.semibold))
                        }
                    }
                }
            }

            if let rows = proposal.preview?.rows, !rows.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(rows.prefix(12).enumerated()), id: \.offset) { _, r in
                        Text([r.date, r.individual, r.service, r.units?.displayText].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundColor(.secondary)
                    }
                    if rows.count > 12 { Text("+\(rows.count - 12) more").font(.caption2).foregroundColor(.secondary) }
                }
            }

            if let effects = proposal.preview?.sideEffects, !effects.isEmpty {
                ForEach(effects, id: \.self) { e in
                    Label(e, systemImage: "bolt.horizontal.circle").font(.caption).foregroundColor(Theme.warning)
                }
            }
            if let why = proposal.escalated_because, !why.isEmpty {
                Text("Needs confirmation: " + why.joined(separator: "; ")).font(.caption).foregroundColor(.secondary)
            }

            if let result = proposal.result {
                if let m = result.message ?? result.evidence, !m.isEmpty {
                    Text(m).font(.caption).foregroundColor(proposal.status == "failed" ? Theme.danger : .secondary)
                }
                if let e = result.error, !e.isEmpty, proposal.status == "failed" {
                    Text(e).font(.caption).foregroundColor(Theme.danger)
                }
                if let url = UnityLinks.webURL(result.link) {
                    Link(destination: url) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.right.square")
                            Text("Open").bold()
                            Text(UnityLinks.display(url, limit: 40)).foregroundColor(.secondary).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.footnote)
                        .foregroundColor(Theme.primary)
                        .padding(.horizontal, 10).frame(minHeight: 34)
                        .background(Theme.primary.opacity(0.12)).cornerRadius(10)
                    }
                    .accessibilityIdentifier("unity.proposal.resultLink")
                }
            }

            if proposal.isPending {
                HStack(spacing: 10) {
                    Button(action: onConfirm) {
                        HStack { if busy { ProgressView().tint(.white) } ; Text("Confirm").bold() }
                            .frame(maxWidth: .infinity).frame(minHeight: 40)
                            .background(Theme.brandGradient).foregroundColor(.white).cornerRadius(10)
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("unity.proposal.confirm")
                    Button(action: onReject) {
                        Text("Decline").bold()
                            .frame(maxWidth: .infinity).frame(minHeight: 40)
                            .background(Color.secondary.opacity(0.15)).foregroundColor(.primary).cornerRadius(10)
                    }
                    .disabled(busy)
                    .accessibilityIdentifier("unity.proposal.reject")
                }
            } else if canUndo {
                Button(action: onUndo) {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .font(.footnote.bold())
                        .frame(maxWidth: .infinity).frame(minHeight: 36)
                        .background(Color.secondary.opacity(0.15)).foregroundColor(.primary).cornerRadius(10)
                }
                .disabled(busy)
                .accessibilityIdentifier("unity.proposal.undo")
            }
        }
        .padding(12)
        .background(Theme.cardBackground)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(tint.opacity(0.35), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityIdentifier("unity.proposal")
    }
}
