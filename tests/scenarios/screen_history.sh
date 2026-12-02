#!/bin/bash
# Looking at an older answer (⌃⌥←) while a screen read is still coming in must not drop the read (headless, nothing on screen).
# It used to: browsing the history moved answerEpoch, the read's callbacks took that for a replaced answer and ignored the rest
# of the stream, the answer (already charged) was lost, and the app stayed busy so the next F8 or F9 did nothing for 45 seconds.
# Checks: the read finishes while the older answer is shown and goes into the history, ⌃⌥→ shows it, and the next F9 answers.
#   screen_history.sh <path-to-Debug-InterviewCopilot.app> [picture.png]
APP="$1"; IMG="${2:-/tmp/glass/screenlab/screen.png}"
[ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
[ -f "$IMG" ] || { echo "no picture at $IMG"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/screenlab; DATA=$WORK/data-history; LOG=$WORK/history.log
# A copy outside any ".../Debug/InterviewCopilot.app" path, so another test's pkill cannot end this run, and ours ends only ours.
RUN=$WORK/run-history; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"
BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"; echo '{"listeningMode":"manual","screenAnswers":true}' > "$DATA/settings.json"; : > "$LOG"
PORT=$((18500 + RANDOM % 90))
MOCK_FIRST_DELAY=3 python3 "$HERE/mock_backend.py" screen-lab $PORT >/dev/null 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_SCREEN_IMAGE="$IMG" REPLYSIS_LOG_FILE="$LOG" \
  "$BIN" >/dev/null 2>&1 & PID=$!
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
sleep 9; cmd start; sleep 2
cmd screen; sleep 7                  # the first answer, for the history
cmd screen; sleep 1.5; cmd prev      # an older answer is looked at while the second read waits on the server
sleep 6; cmd dump; sleep 1
cmd live; sleep 1; cmd dump; sleep 1
cmd screen; sleep 7; cmd dump; sleep 1
reads=$(grep -c "Screen analysis complete" "$LOG")
D=$(grep "FLOWSTATE: step" "$LOG")
[ "$(grep -c 'Screen analysis triggered' "$LOG")" -eq 3 ] && ok "all three reads started" || no "a read did not start (the app was left busy)"
[ "$reads" -eq 3 ] && ok "all three reads finished, the one that came in while an older answer was shown included" || no "only $reads of 3 reads finished"
echo "$D" | sed -n 1p | grep -q "history=2" && ok "the read that came in during browsing went into the history" || no "the read during browsing is not in the history"
echo "$D" | sed -n 2p | grep -q "answer='From your screen  SAY THIS" && ok "⌃⌥→ shows the new screen answer" || no "⌃⌥→ does not show the new screen answer"
echo "$D" | sed -n 3p | grep -q "history=3" && ok "the next F9 answered" || no "the next F9 did not answer"
kill $PID $MOCK 2>/dev/null; wait $PID $MOCK 2>/dev/null
[ $fail -eq 0 ] && echo "SCREEN HISTORY: all checks passed" || echo "SCREEN HISTORY: FAILED"
exit $fail
