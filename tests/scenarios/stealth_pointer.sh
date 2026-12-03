#!/bin/bash
# The pointer is in a screen share even when Replysis is hidden (Windows MAC_CATCHUP 2026-12-01): over a text box it became an
# I-beam floating over empty desktop. While stealth is on no Replysis window sets a pointer of its own (cursor rects off);
# stealth off gives them back. Real app (Debug, invisible), its own copy and data folder; the mouse is never moved.
#   stealth_pointer.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"; [ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/pointerlab; DATA=$WORK/data; LOG=$WORK/run.log
RUN=$WORK/run; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"; BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"; echo '{"listeningMode":"manual"}' > "$DATA/settings.json"; : > "$LOG"
PORT=$((18700 + RANDOM % 50))
python3 "$HERE/mock_backend.py" healthy-credits $PORT >/dev/null 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_LOG_FILE="$LOG" "$BIN" >/dev/null 2>&1 & PID=$!
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
state(){ cmd dump; sleep 1.5; grep "FLOWSTATE: step" "$LOG" | tail -1; }
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
sleep 9; cmd start; sleep 2
S=$(state); R=$(echo "$S" | sed -E 's/.*pointerrects=([0-9]+)of([0-9]+).*/\1 \2/')
set -- $R; [ "${1:-x}" = "0" ] && [ "${2:-0}" -ge 1 ] && ok "stealth on: none of the $2 windows sets its own pointer" || no "stealth on: ${1:-?} of ${2:-?} windows still set a pointer"
cmd stealth-off; sleep 1; S=$(state); R=$(echo "$S" | sed -E 's/.*pointerrects=([0-9]+)of([0-9]+).*/\1 \2/')
set -- $R; [ "${1:-0}" = "${2:-x}" ] && ok "stealth off: every window has its own pointers again" || no "stealth off: only ${1:-?} of ${2:-?} windows got their pointers back"
cmd stealth-on; sleep 1; S=$(state); R=$(echo "$S" | sed -E 's/.*pointerrects=([0-9]+)of([0-9]+).*/\1 \2/')
set -- $R; [ "${1:-x}" = "0" ] && ok "stealth on again: plain arrow again" || no "stealth on again: ${1:-?} windows set a pointer"
kill $PID $MOCK 2>/dev/null; wait $PID $MOCK 2>/dev/null
[ $fail -eq 0 ] && echo "STEALTH POINTER: all checks passed" || echo "STEALTH POINTER: FAILED"
exit $fail
