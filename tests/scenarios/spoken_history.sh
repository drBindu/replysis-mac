#!/bin/bash
# Looking at an older answer (⌃⌥←) while a spoken answer is still coming in must not drop it (headless, nothing on screen).
# The same bug the screen read had (92ec3e5): browsing moved answerEpoch, the stream took that for a replaced answer, the
# answer (already charged) was lost and the app stayed busy. Checks: the answer finishes while the older one is shown, goes
# into the history, ⌃⌥→ shows it, and the next question is answered.
#   spoken_history.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"
[ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/spokenlab; DATA=$WORK/data; LOG=$WORK/history.log
RUN=$WORK/run; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"   # its own copy: no other test's pkill ends it
BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"; echo '{"listeningMode":"manual"}' > "$DATA/settings.json"; : > "$LOG"
PORT=$((18600 + RANDOM % 90))
MOCK_ASK_WORDS=150 python3 "$HERE/mock_backend.py" healthy-credits $PORT >/dev/null 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_LOG_FILE="$LOG" "$BIN" >/dev/null 2>&1 & PID=$!
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
sleep 9; cmd start; sleep 2
cmd "ask What is a mutex?"; sleep 7                       # the first answer, for the history
cmd "ask What is a semaphore?"; sleep 1.5; cmd prev       # an older answer is looked at while the second waits on the server
sleep 6; cmd dump; sleep 1
cmd live; sleep 1; cmd dump; sleep 1
cmd "ask What is a deadlock?"; sleep 7; cmd dump; sleep 1
done_n=$(grep -c "LATENCY: complete" "$LOG")
D=$(grep "FLOWSTATE: step" "$LOG")
[ "$done_n" -eq 3 ] && ok "all three answers finished, the one that came in while an older answer was shown included" || no "only $done_n of 3 answers finished"
echo "$D" | sed -n 1p | grep -q "history=2" && ok "the answer that came in during browsing went into the history" || no "the answer during browsing is not in the history"
echo "$D" | sed -n 2p | grep -q "answer='Q: What is a semaphore?" && ok "⌃⌥→ shows the new answer" || no "⌃⌥→ does not show the new answer"
echo "$D" | sed -n 3p | grep -q "history=3" && ok "the next question was answered" || no "the next question was not answered"
kill $PID $MOCK 2>/dev/null; wait $PID $MOCK 2>/dev/null
[ $fail -eq 0 ] && echo "SPOKEN HISTORY: all checks passed" || echo "SPOKEN HISTORY: FAILED"
exit $fail
