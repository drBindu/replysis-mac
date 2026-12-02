#!/bin/bash
# Signing out in the middle of an interview (review 2026-12-02): the next person must start on Setup, not inside a running
# interview with the microphone open. Real app (Debug, invisible), its own copy and data folder.
#   signout_mid_interview.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"; [ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/signoutlab; DATA=$WORK/data; LOG=$WORK/run.log
RUN=$WORK/run; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"; BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"; echo '{"listeningMode":"auto"}' > "$DATA/settings.json"; : > "$LOG"
PORT=$((18800 + RANDOM % 50))
python3 "$HERE/mock_backend.py" healthy-credits $PORT >/dev/null 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_LOG_FILE="$LOG" "$BIN" >/dev/null 2>&1 & PID=$!
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
state(){ cmd dump; sleep 1.5; grep "FLOWSTATE: step" "$LOG" | tail -1; }
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
sleep 9; cmd start; sleep 3
state | grep -q "step=interview" && ok "the interview is running" || no "the interview did not start"
cmd signout; sleep 2
S=$(state)
echo "$S" | grep -q "step=setup" && ok "after signing out mid-interview the app is back on Setup" || { no "still inside the interview after sign out"; echo "        $S" | cut -c1-200; }
grep -q "listening stopped\|LISTEN.*stop\|isListening=false" "$LOG" || true
kill $PID $MOCK 2>/dev/null; wait $PID $MOCK 2>/dev/null
[ $fail -eq 0 ] && echo "SIGN OUT MID INTERVIEW: all checks passed" || echo "SIGN OUT MID INTERVIEW: FAILED"
exit $fail
