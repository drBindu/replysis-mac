#!/bin/bash
# An engine that dies right after it starts is not relaunched at once, forever (review 2026-12-02): every engine is killed
# 0.3 s after it appears, for 20 s. With the backoff (1, 2, 4, 8 ... s) that is at most 6 launches; before, about one every
# 0.4 s. Real app (Debug, invisible), only engines that are children of this test copy are touched.
#   engine_quick_exit_backoff.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"; [ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/enginequick; DATA=$WORK/data; LOG=$WORK/run.log
RUN=$WORK/run; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"; BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"; echo '{"listeningMode":"manual","screenAnswers":false}' > "$DATA/settings.json"; : > "$LOG"
PORT=$((18990 + RANDOM % 9))
python3 "$HERE/mock_backend.py" engine-lab $PORT >/dev/null 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_LOG_FILE="$LOG" "$BIN" >/dev/null 2>&1 & PID=$!
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
sleep 8
M=$(wc -l < "$LOG"); end=$(( $(date +%s) + 20 ))
while [ $(date +%s) -lt $end ]; do
  for e in $(ps -axo pid=,ppid=,command= | awk -v p=$PID '$2==p && /speechmatics_engine/ {print $1}'); do sleep 0.3; kill -9 $e 2>/dev/null; done
  sleep 0.05
done
N=$(sed -n "$((M+1)),\$p" "$LOG" | grep -c 'Audio mode')
[ "$N" -le 6 ] && ok "an engine dying at start was relaunched $N times in 20 s (backing off)" || no "an engine dying at start was relaunched $N times in 20 s"
sed -n "$((M+1)),\$p" "$LOG" | grep -q 'next start in' && ok "the wait is said in the log" || no "no backoff in the log"
sleep 2; kill $PID 2>/dev/null; sleep 1
[ -z "$(ps -axo ppid=,command= | awk -v p=$PID '$1==p && /speechmatics_engine/')" ] && ok "no engine left after quitting" || no "an engine was left"
kill $MOCK 2>/dev/null; wait $PID $MOCK 2>/dev/null
[ $fail -eq 0 ] && echo "ENGINE QUICK EXIT: all checks passed" || echo "ENGINE QUICK EXIT: FAILED"
exit $fail
