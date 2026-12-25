#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Cookbook (Recipe Inbox + Master Cookbook) — iOS check, 2026-12-25.
#   [0] offline unit tests: the REAL EVVMobile/Models/CookbookModels.swift +
#       cookbook_test.swift compiled with swiftc (decode/API mapping/display)
#   [1] wiring greps (isolated client, More-tab gate, source always shown,
#       project registration, no signing/bundle/version drift)
#   [2] simulator compile of BOTH schemes (no signing)
# Run from anywhere:  bash docs/cookbook-check/check.sh [--no-build]
# ---------------------------------------------------------------------------
set -u
cd "$(dirname "$0")/../.."
pass=0; fail=0
ok() { if eval "$2"; then pass=$((pass+1)); echo "  ✓ $1"; else fail=$((fail+1)); echo "  ✗ $1"; fi; }
M=EVVMobile/Models/CookbookModels.swift
A=EVVMobile/Services/CookbookAPI.swift
V=EVVMobile/Views/Cookbook
P=EVVMobile.xcodeproj/project.pbxproj
BASE=$(git merge-base HEAD origin/main 2>/dev/null || echo HEAD)

echo "[0] offline unit tests (real model file)"
T=$(mktemp -d /tmp/evv-cookbook.XXXX)
cp $M "$T/CookbookModels.swift"; cp docs/cookbook-check/cookbook_test.swift "$T/main.swift"
if swiftc -o "$T/run" "$T/CookbookModels.swift" "$T/main.swift" 2>"$T/compile.log" && "$T/run" > "$T/out.log"; then
  pass=$((pass+1)); echo "  ✓ $(tail -1 "$T/out.log")"
else
  fail=$((fail+1)); echo "  ✗ cookbook_test.swift"; cat "$T/compile.log" "$T/out.log" 2>/dev/null | grep -v '✓' | tail -30
fi

echo "[1] wiring"
ok "models file is Foundation-only (no SwiftUI/UIKit)" '! grep -qE "^import (SwiftUI|UIKit)" $M'
ok "CookbookAPI only borrows APIClient.cookbookRoundTrip + baseURL (isolated)" '[ "$(grep -o "APIClient\.shared\.[a-zA-Z]*" $A | sort -u | tr "\n" " ")" = "APIClient.shared.baseURL APIClient.shared.cookbookRoundTrip " ]'
ok "APIClient.cookbookRoundTrip uses addAuth + performRequest + checkAuth" 'awk "/func cookbookRoundTrip/,/^    }/" EVVMobile/Services/APIClient.swift | grep -q addAuth && awk "/func cookbookRoundTrip/,/^    }/" EVVMobile/Services/APIClient.swift | grep -q performRequest && awk "/func cookbookRoundTrip/,/^    }/" EVVMobile/Services/APIClient.swift | grep -q checkAuth'
ok "cookbook never enters the offline queue / LocalCache / AppState" '! grep -qiE "cookbook|recipe" EVVMobile/Models/Models.swift EVVMobile/Services/LocalCache.swift EVVMobile/State/AppState.swift'
ok "More tab: row only when status probe succeeds, server mode, not demo" 'grep -q "if let cb = cookbookStatus" EVVMobile/Views/More/MoreView.swift && grep -q "guard appState.mode == .server, !appState.isDemoMode" EVVMobile/Views/More/MoreView.swift'
ok "tab bar unchanged (no Cookbook tab — 5-tab cap)" '! grep -q "CookbookView" EVVMobile/App/RootView.swift'
ok "detail renders RecipeSourceBlock unconditionally + rows show source" 'grep -q "^                RecipeSourceBlock(recipe: recipe)" $V/RecipeDetailView.swift && grep -q "recipe.sourceDisplayName" $V/CookbookView.swift'
ok "import + edit + archive are online-gated" 'grep -q "disabled(busy || normalized == nil || !online)" $V/RecipeImportSheet.swift && [ "$(grep -c "disabled(!appState.effectivelyOnline)" $V/RecipeDetailView.swift)" -eq 2 ]'
for f in CookbookModels CookbookAPI CookbookView RecipeDetailView RecipeImportSheet; do
  ok "$f.swift registered in live target (4 pbxproj entries)" '[ "$(grep -c "$f.swift" $P)" -eq 4 ]'
done
ok "bundle ids untouched" 'grep -q "PRODUCT_BUNDLE_IDENTIFIER = net.fbhi.evvmobile;" $P && grep -q "PRODUCT_BUNDLE_IDENTIFIER = net.fbhi.evvmobile.staging;" $P'
ok "no Info.plist/entitlements/xcconfig/project.yml change vs merge-base" '[ -z "$(git diff --name-only $BASE -- EVVMobile/Info.plist EVVMobile.entitlements EVVMobile/Config project.yml)" ]'
ok "pbxproj diff touches no signing/bundle/version/deployment settings" '! git diff $BASE -- $P | grep -E "^[+-][^+-]" | grep -qE "CODE_SIGN|DEVELOPMENT_TEAM|BUNDLE_IDENTIFIER|DEPLOYMENT_TARGET|PROVISIONING|CURRENT_PROJECT_VERSION|MARKETING_VERSION"'

if [ "$*" != "--no-build" ]; then
  echo "[2] simulator compile, both schemes, no signing (takes a few minutes)"
  for s in EVVMobile EVVMobileStaging; do
    if xcodebuild build -project EVVMobile.xcodeproj -scheme $s -destination 'generic/platform=iOS Simulator' \
         -derivedDataPath "$T/dd" CODE_SIGNING_ALLOWED=NO > "$T/build-$s.log" 2>&1; then
      pass=$((pass+1)); echo "  ✓ $s BUILD SUCCEEDED"
    else
      fail=$((fail+1)); echo "  ✗ $s build failed"; grep -E "error:" "$T/build-$s.log" | head -20
    fi
  done
fi

echo "cookbook-check: $pass passed, $fail failed"
[ $fail -eq 0 ]
