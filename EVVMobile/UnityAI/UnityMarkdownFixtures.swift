#if DEBUG
import SwiftUI

// Unity AI (2027-01-01) — regression fixtures for chat rendering. (a) a claims
// report with a 5-column pipe table and a Details tail after the marker; (b) an
// email-triage answer with bullets and bold. UnityAITests asserts these parse to
// native blocks (a .table, no raw pipes) and the previews below render them.

enum UnityMarkdownFixtures {
    static let claimsReport = """
    Here's the **December claims status** for the Lancaster region. Two claims need attention before the 15th.

    | Individual | Service | Units | Billed | Status |
    |:-----------|:--------|------:|-------:|:------:|
    | J. Doe | HCBS W7060 | 120 | $4,380.00 | **Paid** |
    | A. Smith | Respite W9862 | 48 | $1,152.00 | Pending |
    | R. Lee | Companion W1726 | 36 | $698.40 | **Denied** — auth expired |
    | M. Cruz | HCBS W7060 | 96 | $3,504.00 | Paid |
    | T. Nguyen | Supported Emp. W9794 | 20 | $1,016.00 | Pending |

    ### Next steps
    1. Renew the **R. Lee** authorization, then resubmit.
    2. Check the two pending claims on the 8th.
       - Use the `835` remittance file to confirm.

    <!--unity:details-->

    **Plan**
    - Pull December claims for the Lancaster region
    - Join remittance status

    **What I did**
    - Ran `claims.search` (region=Lancaster, month=2026-12) → 5 rows
    - Read remittance 835 batch #4411

    ### Sources
    - [Claims report — Dec 2026](https://d2vx4uq6k3g4bo.cloudfront.net/billing/claims?month=2026-12)
    - [Remittance batch 4411](https://d2vx4uq6k3g4bo.cloudfront.net/billing/remits/4411)
    """

    static let emailTriage = """
    You have **4 emails** that need a reply today:

    - **Tracy Green** — payroll cutoff moved to *Thursday*; confirm hours by noon.
    - **Charles Taylor** — wants the H/CBS staffing plan. Draft attached.
      - Second level: he asked for the weekend roster too.
    - **Amy Saylor** — incident report #IR-2291 needs your sign-off.
    - Freshdesk digest: https://fbhi.freshdesk.com/a/tickets/filters/all_tickets

    Everything else is FYI — nothing else is urgent. Inline `code` and a [link](https://example.com) render too.

    ```
    Reply-All drafts: 2
    Archived: 17
    ```
    """

    /// Build 41-style history: no marker, tail starts at **What I did**.
    static let legacyNoMarker = """
    J. Doe has **two visits** on Thursday.

    **What I did**
    - Searched visits by date

    Sources:
    - [Visit 123](https://example.com/visits/123)
    """
}

struct UnityMarkdownFixtures_Previews: PreviewProvider {
    static var previews: some View {
        Group {
            ScrollView {
                VStack(spacing: 12) {
                    UnityAssistantMessageView(text: UnityMarkdownFixtures.claimsReport)
                    UnityAssistantMessageView(text: UnityMarkdownFixtures.emailTriage)
                    UnityAssistantMessageView(text: UnityMarkdownFixtures.legacyNoMarker)
                }
                .padding(12)
            }
            .background(Theme.screenBackground)
            .previewDisplayName("Transcript")

            UnityDetailsSheet(details: UnityAnswerSplit.split(UnityMarkdownFixtures.claimsReport).details)
                .previewDisplayName("Details sheet")
        }
    }
}
#endif
