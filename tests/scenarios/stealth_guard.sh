#!/bin/bash
# Stealth Mode hides every Replysis window from the FIRST frame, and nothing a person does lowers it (headless, nothing on screen).
# The guard that hides each window as it is ordered in (StealthWindows) logs "was on screen before it was hidden" whenever it finds a
# window already showing with the wrong setting, i.e. a window a screen share could have caught. It used to be installed from the
# main view's onAppear, after the main window was already on screen (shown capturable, hidden 36 ms later). With Stealth on this checks:
#   1. no window was ever on screen before it was hidden: at launch, opening Past Sessions, the profile menu, and screen reads;
#   2. every window of the app says sharingType=0 after each of those, screen reads (F9, F8) included;
# and with Stealth off (control) that the windows say 1, so the check can see the setting at all.
#   stealth_guard.sh <path-to-Debug-InterviewCopilot.app> [picture.png]
APP="$1"; IMG="${2:-/tmp/glass/screenlab/screen.png}"
[ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/screenlab; mkdir -p $WORK
# A copy outside any ".../Debug/InterviewCopilot.app" path, so another test's pkill cannot end this run, and ours ends only ours.
RUN=$WORK/run-guard; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"
BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
[ -f "$IMG" ] || { echo "no picture at $IMG"; exit 2; }
swiftc -O -o $WORK/axpress "$HERE/axpress.swift" 2>/dev/null
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
pkill -f "$BIN" 2>/dev/null; sleep 1

run() {   # run <label> <extra settings json> <wanted sharingType>
  local label="$1" extra="$2" want="$3" PORT=$((18600 + RANDOM % 90)) DATA=$WORK/data-guard LOG=$WORK/guard.log
  rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"; echo "{\"listeningMode\":\"manual\"$extra}" > "$DATA/settings.json"; : > "$LOG"
  python3 "$HERE/mock_backend.py" screen-lab $PORT >/dev/null 2>&1 & local MOCK=$!; sleep 1
  env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
    REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_SCREEN_IMAGE="$IMG" REPLYSIS_LOG_FILE="$LOG" \
    "$BIN" >/dev/null 2>&1 & local PID=$!
  cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
  check() {   # check <state>
    local L; L=$(wc -l < "$LOG"); cmd capturable; sleep 2
    local line; line=$(sed -n "$((L+1)),\$p" "$LOG" | grep "FLOWSTATE: this app.s windows" | tail -1 | sed 's/^.*this app.s windows: //')
    local total wrong; total=$(echo "$line" | tr '|' '\n' | grep -c sharingType); wrong=$(echo "$line" | tr '|' '\n' | grep sharingType | grep -vc "sharingType=$want")
    [ "$total" -ge 1 ] && [ "$wrong" -eq 0 ] && ok "$label, $1: all $total windows say sharingType=$want" || { no "$label, $1: $wrong of $total windows are not $want"; echo "        $line" | cut -c1-260; }
  }
  sleep 10; check "after launch"
  $WORK/axpress $PID "Account" | grep -q "press: ok" && { sleep 2; check "profile menu open"; } || echo "  SKIP  $label: the profile button is not reachable through accessibility here"
  cmd sessions; sleep 3; check "Past Sessions open"; cmd closesessions; sleep 2
  cmd start; sleep 2
  cmd screen; sleep 4; check "after a main screen read (F9)"
  cmd screenwin; sleep 4; check "after a this screen read (F8)"
  local leaks; leaks=$(grep -c "was on screen before it was hidden" "$LOG")
  if [ "$want" = 0 ]; then
    [ "$leaks" -eq 0 ] && ok "$label: no window was ever on screen before it was hidden" || { no "$label: $leaks windows were on screen before they were hidden"; grep "was on screen before" "$LOG" | sed 's/^/        /' | cut -c1-200; }
    grep -q "LATENCY: screen first word" "$LOG" && ok "$label: the screen reads answered" || no "$label: the screen reads did not answer"
  fi
  kill $PID $MOCK 2>/dev/null; wait $PID $MOCK 2>/dev/null; sleep 1
}
run "Stealth on" "" 0
run "Stealth off" ',"stealthModeEnabled":false' 1
pkill -f "$BIN" 2>/dev/null
[ $fail -eq 0 ] && echo "STEALTH GUARD: all checks passed" || echo "STEALTH GUARD: FAILED"
exit $fail
