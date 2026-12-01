#!/usr/bin/env bash
# Build 129 — Seizure Log card simulator check against STAGING (read-only proxy;
# the only upstream write is the 60 s one-time web-session handoff token).
#   bash docs/seizure-card-check/run.sh card   S220   # staff with individuals today → card, badge, tap → signed-in form, My logs
#   bash docs/seizure-card-check/run.sh hidden S013   # enabled persona, no individuals today → card absent (eMAR parity)
# Needs AWS creds for 267278679533 (reads SESSION_SECRET from evv-staging/app-env
# to mint a 3 h mv1 token; nothing is printed). Pick a SIM id with `xcrun simctl list`.
set -u
cd "$(dirname "$0")/../.."
EXPECT=${1:-card}; SID=${2:-S220}; SIM=${SIM:-3A29F72D-3C94-4AA6-9904-22735DF51765}
rm -f /tmp/scc_${EXPECT}_* /tmp/scc_expect_hidden
[ "$EXPECT" = hidden ] && touch /tmp/scc_expect_hidden
TOKEN=$(node -e '
const crypto=require("crypto");const {execSync}=require("child_process");
const env=JSON.parse(JSON.parse(execSync("aws secretsmanager get-secret-value --secret-id evv-staging/app-env --region us-east-2 --output json").toString()).SecretString);
const p=Buffer.from(JSON.stringify({sid:process.argv[1],v:1,iat:Date.now(),exp:Date.now()+3*3600e3})).toString("base64url");
process.stdout.write("mv1."+p+"."+crypto.createHmac("sha256",env.SESSION_SECRET).update(p).digest("base64url"));' "$SID")
cp EVVMobileUITests/MyDocumentsShotTests.swift /tmp/MyDocumentsShotTests.swift.orig
cp docs/seizure-card-check/SeizureCardShotTests.swift EVVMobileUITests/MyDocumentsShotTests.swift
EVV_MOBILE_TOKEN=$TOKEN EVV_STAFF_ID=$SID python3 docs/seizure-card-check/proxy.py 8767 > /tmp/scc_proxy_$EXPECT.log 2>&1 &
PP=$!
sleep 1
xcodebuild test -project EVVMobile.xcodeproj -scheme EVVMobile -destination "id=$SIM" \
  -only-testing:EVVMobileUITests/SeizureCardShotTests CODE_SIGNING_ALLOWED=NO > /tmp/scc_test_$EXPECT.log 2>&1
RC=$?
kill $PP
cp /tmp/MyDocumentsShotTests.swift.orig EVVMobileUITests/MyDocumentsShotTests.swift
rm -f /tmp/scc_expect_hidden
cat /tmp/scc_${EXPECT}_results.txt; echo
grep -E '(seizure|handoff|REFUSED)' /tmp/scc_proxy_$EXPECT.log
exit $RC
