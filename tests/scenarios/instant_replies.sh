#!/bin/bash
# Turns with nothing to answer get the app's own reply at once, with no request and no charge (Windows MAC_CATCHUP 2026-11-29 and
# 2026-11-30 rounds 23, 24 and 25): call checks, holds, acknowledgements, greetings and small talk that fit what was said, and
# "That's all from my side". Runs the REAL app (a Debug build, invisible) against the fake server, types each turn into the Ask bar,
# then checks the saved interview for the replies and the fake server for the requests. A real question after them still asks.
#   instant_replies.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"; BIN="$APP/Contents/MacOS/InterviewCopilot"
[ -x "$BIN" ] || { echo "no app at $APP"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT=/tmp/glass/lab/mock-instant.out; DATA=/tmp/glass/lab/data-instant
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
mkdir -p /tmp/glass/lab
PORT=$((19600 + RANDOM % 90)); rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"
echo '{"listeningMode":"manual"}' > "$DATA/settings.json"
python3 "$HERE/mock_backend.py" healthy-credits $PORT > "$OUT" 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=fresh REPLYSIS_TEST_USER=instant-user \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch "$BIN" >/dev/null 2>&1 & PID=$!
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
asks(){ grep -cE '^REQ POST /api/v1/interview/(ask|analyze-screen)' "$OUT"; }

sleep 10
cmd micseen; cmd start; sleep 4
BEFORE=$(asks)
for turn in "Can you hear me?" "Nice to meet you." "Good morning." "Let me check something." "Okay, interesting." "Can you see my screen now?" "That's all from my side."; do
  cmd "ask $turn"; sleep 2
done
AFTER_LOCAL=$(asks)
cmd "ask What is a mutex?"; sleep 6
AFTER_REAL=$(asks)
cmd finish; sleep 4
cmd closesessions; sleep 1
cmd quitapp; for i in $(seq 1 60); do kill -0 $PID 2>/dev/null || break; sleep 0.1; done; kill $PID 2>/dev/null
sleep 0.5; kill $MOCK 2>/dev/null

[ "$AFTER_LOCAL" = "$BEFORE" ] && ok "seven local turns sent no request and cost nothing ($BEFORE before, $AFTER_LOCAL after)" || no "a local turn reached the server ($BEFORE before, $AFTER_LOCAL after)"
[ "$AFTER_REAL" -gt "$AFTER_LOCAL" ] && ok "a real question after them still asks the server" || no "the real question never reached the server"
LOG=$(ls "$DATA"/interview_*.txt 2>/dev/null | head -1)
[ -n "$LOG" ] || { no "no saved interview"; exit 1; }
expect(){ grep -qF -- "$2" "$LOG" && ok "'$1' got '$2'" || no "'$1' did not get '$2'"; }
expect "Can you hear me?" "A: Yes, I can hear you clearly."
expect "Nice to meet you." "A: Nice to meet you too."
expect "Good morning." "A: Good morning, thank you for having me."
expect "Let me check something." "A: Sure, take your time."
expect "Okay, interesting." "A: Sure."
expect "Can you see my screen now?" "A: Yes, I can see your screen."
expect "That's all from my side." "A: Thank you for your time."
grep -qiE 'excited|great to be here|Doing really well|!' <(grep '^A:' "$LOG" | head -7) && no "a canned excited line is still used" || ok "no exclamation marks or excited lines"
exit $fail
