#!/usr/bin/env bash
# End-to-end smoke test through nginx. Requires: docker compose up -d
# Usage: ./smoke.sh [base_url]
set -euo pipefail

BASE="${1:-http://localhost:8080}"
ENV_FILE="$(dirname "$0")/.env"
TOKEN="${API_TOKEN:-$(grep -E '^API_TOKEN=' "$ENV_FILE" | cut -d= -f2-)}"
AUTH="Authorization: Bearer ${TOKEN}"
TMP="$(mktemp -d)"
ID=""; SYN_ID=""; NEG_ID=""
cleanup() {
  for resource in "$ID" "$SYN_ID" "$NEG_ID"; do
    if [ -n "$resource" ]; then curl -s -X DELETE -H "$AUTH" "$BASE/api/v1/experiments/$resource" >/dev/null || true; fi
  done
  rm -rf "$TMP"
}
trap cleanup EXIT
RUN_KEY="smoke-$(python3 -c 'import uuid; print(uuid.uuid4().hex)')"

# Real 1x1 JPEG: the server checks the SOI marker before storing.
JPEG_B64="/9j/4AAQSkZJRgABAQEAYABgAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPDc0NDL/wAALCAABAAEBAREA/8QAFAABAAAAAAAAAAAAAAAAAAAACf/EABQQAQAAAAAAAAAAAAAAAAAAAAD/2gAIAQEAAD8AKp//2Q=="

pass() { printf '  \033[32mPASS\033[0m %s\n' "$1"; }
fail() { printf '  \033[31mFAIL\033[0m %s\n' "$1"; exit 1; }
check() { [ "$2" = "$3" ] || fail "$1 (expected '$3', got '$2')"; pass "$1"; }
json() { python3 -c "import json,sys;d=json.load(sys.stdin);print(eval('d'+sys.argv[1]))" "$1"; }

printf '\n== health & auth ==\n'
check "healthz is ok" "$(curl -s "$BASE/healthz" | json "['status']")" "ok"
check "protected route rejects anonymous" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/api/v1/experiments")" "401"
check "protected route rejects bad token" \
  "$(curl -s -o /dev/null -w '%{http_code}' -H 'Authorization: Bearer nope' "$BASE/api/v1/experiments")" "401"

printf '\n== forwarded-for cannot be forged ==\n'
OBS="$(curl -s -H "$AUTH" -H 'X-Forwarded-For: 8.8.8.8' "$BASE/api/v1/network/observe")"
check "forged prefix is discarded by nginx" \
  "$(echo "$OBS" | json "['observed_ip_masked'].startswith('8.8.8')")" "False"
check "observation is preview only" "$(echo "$OBS" | json "['preview_only']")" "True"

printf '\n== observed experiment: server-side sample ==\n'
CREATE=$(curl -s -X POST "$BASE/api/v1/experiments" -H "$AUTH" -H 'Content-Type: application/json' \
  -H "Idempotency-Key: $RUN_KEY" -d '{
    "mode":"observed",
    "location":{"lat":30.29,"lon":120.16,"accuracy_m":25,"source":"device",
                "permission_state":"granted","captured_at":"2026-11-29T10:00:00Z"}}')
ID=$(echo "$CREATE" | json "['id']")
check "network sample comes from the server" \
  "$(echo "$CREATE" | json "['network_sample']['source']")" "server_observed"
check "no fixture on observed experiments" \
  "$(echo "$CREATE" | json "['network_sample']['fixture_id']")" "None"

printf '\n== idempotency ==\n'
REPLAY=$(curl -s -o "$TMP/replay.json" -w '%{http_code}' -X POST "$BASE/api/v1/experiments" \
  -H "$AUTH" -H 'Content-Type: application/json' -H "Idempotency-Key: $RUN_KEY" -d '{
    "mode":"observed",
    "location":{"lat":30.29,"lon":120.16,"accuracy_m":25,"source":"device",
                "permission_state":"granted","captured_at":"2026-11-29T10:00:00Z"}}')
check "replay answers 200" "$REPLAY" "200"
check "replay returns the same resource" "$(json "['id']" < "$TMP/replay.json")" "$ID"
check "same key, different payload conflicts" \
  "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/api/v1/experiments" -H "$AUTH" \
      -H 'Content-Type: application/json' -H "Idempotency-Key: $RUN_KEY" \
      -d '{"mode":"synthetic","fixture_id":"fx-tokyo-01"}')" "409"

printf '\n== synthetic experiment & rule engine ==\n'
SYN=$(curl -s -X POST "$BASE/api/v1/experiments" -H "$AUTH" -H 'Content-Type: application/json' -d '{
  "mode":"synthetic","fixture_id":"fx-tokyo-01",
  "location":{"lat":35.68,"lon":139.76,"accuracy_m":30,"source":"synthetic",
              "permission_state":"granted","captured_at":"2026-11-29T10:00:00Z"}}')
SYN_ID=$(echo "$SYN" | json "['id']")
check "synthetic uses a fixture sample" \
  "$(echo "$SYN" | json "['network_sample']['source']")" "fixture"
EVAL=$(curl -s -X POST "$BASE/api/v1/experiments/$SYN_ID/evaluate" -H "$AUTH" \
  -H 'Content-Type: application/json' -d '{}')
check "tokyo coordinates are compatible" "$(echo "$EVAL" | json "['result']")" "compatible"
check "radius disclaimer travels with the result" \
  "$(echo "$EVAL" | json "['reasons']")" "['radius_not_boundary']"

printf '\n== validation ==\n'
check "synthetic without fixture is rejected" \
  "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/api/v1/experiments" -H "$AUTH" \
      -H 'Content-Type: application/json' -d '{"mode":"synthetic"}')" "422"
check "out-of-range latitude is rejected" \
  "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/api/v1/experiments" -H "$AUTH" \
      -H 'Content-Type: application/json' -d '{"mode":"synthetic","fixture_id":"fx-tokyo-01",
        "location":{"lat":91,"lon":0,"accuracy_m":1,"source":"synthetic",
                    "permission_state":"granted","captured_at":"now"}}')" "422"

printf '\n== photo ==\n'
python3 -c "import base64,sys; open(sys.argv[1],'wb').write(base64.b64decode(sys.argv[2]))" "$TMP/photo.jpg" "$JPEG_B64"
PHOTO=$(curl -s -X POST "$BASE/api/v1/experiments/$SYN_ID/photo" -H "$AUTH" \
  -F "file=@$TMP/photo.jpg;type=image/jpeg")
check "upload returns a sha256" \
  "$(echo "$PHOTO" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["sha256"]))')" "64"
check "duplicate upload is refused" \
  "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/api/v1/experiments/$SYN_ID/photo" \
      -H "$AUTH" -F "file=@$TMP/photo.jpg;type=image/jpeg")" "409"

# Negative checks need an experiment that has no photo yet.
NEG_ID=$(curl -s -X POST "$BASE/api/v1/experiments" -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"mode":"synthetic","fixture_id":"fx-saopaulo-01","location":{"lat":-23.55,"lon":-46.63,
        "accuracy_m":40,"source":"synthetic","permission_state":"granted",
        "captured_at":"2026-11-29T10:00:00Z"}}' | json "['id']")
check "non-jpeg is refused" \
  "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/api/v1/experiments/$NEG_ID/photo" \
      -H "$AUTH" -F "file=@$TMP/photo.jpg;type=image/png")" "415"
head -c 11000000 /dev/zero > "$TMP/big.jpg"
printf '\xff\xd8\xff' | dd of="$TMP/big.jpg" conv=notrunc status=none
check "oversize upload is refused" \
  "$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE/api/v1/experiments/$NEG_ID/photo" \
      -H "$AUTH" -F "file=@$TMP/big.jpg;type=image/jpeg")" "413"
check "experiment is completed" \
  "$(curl -s -H "$AUTH" "$BASE/api/v1/experiments/$SYN_ID" | json "['status']")" "completed"

printf '\n== delete ==\n'
check "delete returns 204" \
  "$(curl -s -o /dev/null -w '%{http_code}' -X DELETE "$BASE/api/v1/experiments/$SYN_ID" -H "$AUTH")" "204"
check "deleted experiment is gone" \
  "$(curl -s -o /dev/null -w '%{http_code}' "$BASE/api/v1/experiments/$SYN_ID" -H "$AUTH")" "404"

printf '\n\033[32mall smoke checks passed\033[0m\n'