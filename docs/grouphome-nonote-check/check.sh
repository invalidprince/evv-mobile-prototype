#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Build 127 — group-home shift card: per-resident "— resident note / Add note"
# rows REMOVED (Nick #evv 2026-11-22: "Add note is not what's used for
# documentation remove it"). Group homes document via the DAILY RECORD.
#
# [A] EXECUTES the real HomeShiftCard.homeNoteTargets (between BEGIN/END
#     home-note-targets-source in HomeShift.swift) + the real HomeNoteTarget
#     struct against stub HomePunch shapes: Main/Assist → no targets; Floater
#     leg or an existing home note → exactly the Home / shift note; an old
#     resident note never resurrects a row.
# [A0] NEGATIVE CONTROL: the pre-127 rule (resident targets + home fallback)
#     must FAIL [A].
# [B] Source wiring: no "resident note" title in HomeShift.swift, DAILY RECORD
#     "Document" row intact, ActiveVisitCard keeps Add Note, no question
#     plumbing left in HomeNoteSheet.
# [C] simulator compile, BOTH schemes (skip: --no-build).
#
# Run from anywhere:  bash docs/grouphome-nonote-check/check.sh [--no-build]
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "$0")/../.."
HS=EVVMobile/Views/Today/HomeShift.swift
WORK=/tmp/evv-grouphome-nonote
mkdir -p "$WORK"
pass=0; fail=0
ok() { if eval "$2"; then pass=$((pass+1)); echo "  ✓ $1"; else fail=$((fail+1)); echo "  ✗ $1"; fi; }

STUBS='
import Foundation
struct HomePunchLeg { let role: String; let clientId: String? }
struct HomePunchNote { let clientId: String?; let body: String }
struct HomePunch { let id: Int; let role: String; let clientId: String?; let legs: [HomePunchLeg]?; let notes: [HomePunchNote]? }
'
TARGET_STRUCT=$(python3 - "$HS" <<'PY'
import sys
s=open(sys.argv[1]).read(); i=s.index("struct HomeNoteTarget"); d=0; j=i
while True:
    if s[j]=="{": d+=1
    elif s[j]=="}":
        d-=1
        if d==0: break
    j+=1
print(s[i:j+1])
PY
)
REAL=$(awk '/BEGIN home-note-targets-source/{f=1;next} /END home-note-targets-source/{f=0} f' "$HS")
OLD='    static func homeNoteTargets(_ p: HomePunch) -> [HomeNoteTarget] {
        var out = ([p.clientId] + (p.legs ?? []).map { $0.clientId }).compactMap { $0 }.map { HomeNoteTarget(punchId: p.id, title: "\($0) — resident note", existingBody: "") }
        if out.isEmpty { out.append(HomeNoteTarget(punchId: p.id, title: "Home / shift note", existingBody: "")) }
        return out
    }'
TESTS='
var bad = 0
func expect(_ c: Bool, _ m: String) { if !c { bad += 1; print("    FAIL: \(m)") } }
let main = HomePunch(id: 1, role: "main", clientId: "C1", legs: [HomePunchLeg(role: "main", clientId: "C1")], notes: [])
expect(HomeShiftCard.homeNoteTargets(main).isEmpty, "Main → no note rows")
let assist = HomePunch(id: 2, role: "assist", clientId: "C2", legs: nil, notes: [HomePunchNote(clientId: "C2", body: "old")])
expect(HomeShiftCard.homeNoteTargets(assist).isEmpty, "Assist with an old resident note → still no rows")
let floater = HomePunch(id: 3, role: "floater", clientId: nil, legs: nil, notes: nil)
let ft = HomeShiftCard.homeNoteTargets(floater)
expect(ft.count == 1 && ft[0].title == "Home / shift note" && ft[0].id == "3-home", "Floater → Home / shift note only")
let switched = HomePunch(id: 4, role: "main", clientId: "C1", legs: [HomePunchLeg(role: "floater", clientId: nil), HomePunchLeg(role: "main", clientId: "C1")], notes: [HomePunchNote(clientId: "", body: "home body"), HomePunchNote(clientId: "C1", body: "res")])
let st = HomeShiftCard.homeNoteTargets(switched)
expect(st.count == 1 && st[0].existingBody == "home body", "Floater leg then Main → home note keeps its body, no resident row")
let homeOnly = HomePunch(id: 5, role: "main", clientId: "C1", legs: nil, notes: [HomePunchNote(clientId: nil, body: "h")])
expect(HomeShiftCard.homeNoteTargets(homeOnly).count == 1, "existing home note stays reachable")
for p in [main, assist, floater, switched, homeOnly] { expect(!HomeShiftCard.homeNoteTargets(p).contains { $0.title.contains("resident note") }, "never a resident note title (punch \(p.id))") }
if bad > 0 { exit(1) }
'
run() { # $1 label, $2 func source
  printf '%s\n%s\nstruct HomeShiftCard {\n%s\n}\n%s\n' "$STUBS" "$TARGET_STRUCT" "$2" "$TESTS" > "$WORK/main.swift"
  swiftc -o "$WORK/t" "$WORK/main.swift" 2>"$WORK/err-$1.txt" || return 2   # compile error ≠ logic failure
  "$WORK/t"
}
echo "[A] real homeNoteTargets"
ok "real rule passes all cases" 'run real "$REAL"'
echo "[A0] negative control"
ok "pre-127 rule compiles and FAILS the same cases" 'run old "$OLD" >/dev/null 2>&1; [ $? -eq 1 ]'
echo "[B] source wiring"
ok "no '— resident note' title in HomeShift.swift" '! grep -q "— resident note\"" "$HS"'
ok "DAILY RECORD section + Document row intact" 'grep -q "Text(\"DAILY RECORD\")" "$HS" && grep -q "Text(\"Document\")" "$HS"'
ok "DOCUMENTATION header only when a home note exists" 'grep -q "if !homeNoteTargets.isEmpty" "$HS"'
ok "HomeNoteSheet has no resident question plumbing" '! grep -q "questionsUnavailable\|answerPayload\|VisitQuestionCard" "$HS"'
ok "ActiveVisitCard keeps Add Note (1:1 visits untouched)" 'grep -rqi "add note" EVVMobile/Views/Today/ActiveVisitCard.swift 2>/dev/null || grep -rqi "Add Note" EVVMobile/Views/Today/*.swift'
if [ "${1:-}" != "--no-build" ]; then
  echo "[C] simulator compile, both schemes"
  for s in EVVMobile EVVMobileStaging; do
    ok "$s builds" 'SDK_STAT_CACHE_ENABLE=NO xcodebuild -project EVVMobile.xcodeproj -scheme '"$s"' -destination "generic/platform=iOS Simulator" -derivedDataPath /tmp/dd-gh-'"$s"' CODE_SIGNING_ALLOWED=NO build >"$WORK/build-'"$s"'.log" 2>&1'
  done
fi
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
