#!/bin/bash
# An engine that dies mid-session is restarted WITH the computer's sound (review 2026-12-02): any exit used to latch
# sysAudioCrashed, so the next engine ran on the microphone alone and the interviewer was never heard. Real app (Debug,
# invisible) against the fake server's engine lab; only engines that are children of this test copy are touched.
#   engine_death_keeps_tap.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"; [ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/enginedeath; DATA=$WORK/data; LOG=$WORK/run.log
RUN=$WORK/run; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"; BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"; echo '{"listeningMode":"manual","screenAnswers":false}' > "$DATA/settings.json"; : > "$LOG"
PORT=$((18950 + RANDOM % 40))
python3 "$HERE/mock_backend.py" engine-lab $PORT >/dev/null 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_LOG_FILE="$LOG" "$BIN" >/dev/null 2>&1 & PID=$!
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
engine(){ ps -axo pid=,ppid=,command= | awk -v p=$PID '$2==p && /speechmatics_engine/ {print $1}' | head -1; }
sleep 8
for round in 1 2 3; do
  E=""; for i in $(seq 1 40); do E=$(engine); [ -n "$E" ] && break; sleep 0.1; done
  [ -n "$E" ] || { no "round $round: no engine to stop"; continue; }
  M=$(wc -l < "$LOG"); kill -9 $E; sleep 7
  NEXT=$(sed -n "$((M+1)),\$p" "$LOG" | grep -E 'Audio mode|tap failed' | head -1)
  echo "$NEXT" | grep -q 'Audio mode: BOTH\|Audio mode: SYSTEM' && ok "round $round: the engine came back with the computer's sound" || no "round $round: the engine came back without the computer's sound: ${NEXT:-no launch}"
done
kill $PID $MOCK 2>/dev/null; wait $PID $MOCK 2>/dev/null
[ $fail -eq 0 ] && echo "ENGINE DEATH: all checks passed" || echo "ENGINE DEATH: FAILED"
exit $fail
