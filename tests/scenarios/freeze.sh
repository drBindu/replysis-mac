#!/bin/bash
# Freeze watchdog (Windows MAC_CATCHUP 2026-11-07 rounds 40, 41 and 55). Runs the REAL app (a Debug build, invisible) against the fake
# server. The flow command "freezemain N" holds the main thread N seconds, as a real freeze would.
#  1. Held 12 s: freeze.flag appears while it is held, is gone after, and admin gets ui-freeze-10s-minor once.
#  2. Held 3 s: nothing is reported.
#  3. Killed while held: the next launch reports previous-run-froze once and removes the flag.
#  4. A clean quit leaves no flag.
#   freeze.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"; BIN="$APP/Contents/MacOS/InterviewCopilot"
[ -x "$BIN" ] || { echo "no app at $APP"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
DATA=/tmp/glass/lab/data-freeze; OUT=/tmp/glass/lab/mock-freeze.out; FLAG="$DATA/freeze.flag"
mkdir -p /tmp/glass/lab; rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"
echo '{"listeningMode":"manual"}' > "$DATA/settings.json"
pkill -f "Debug/InterviewCopilot.app/Contents/MacOS" 2>/dev/null; sleep 1
PORT=$((20700 + RANDOM % 90))
python3 "$HERE/mock_backend.py" healthy-credits $PORT > "$OUT" 2>&1 & MOCK=$!; sleep 1
launch(){ env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch "$BIN" >/dev/null 2>&1 & PID=$!; }
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
gone(){ for i in $(seq 1 80); do kill -0 $PID 2>/dev/null || return 0; sleep 0.1; done; return 1; }
reports(){ grep -c "^CLIENT-ERROR type=Problem.$1 " "$OUT"; }

launch; sleep 10
cmd "freezemain 3"; sleep 6
[ "$(reports 'ui-freeze')" = "0" ] && [ ! -f "$FLAG" ] && ok "a 3 s hold is not a freeze: nothing reported, no flag" || no "a 3 s hold was taken for a freeze"
cmd "freezemain 14"; sleep 12.5
[ -f "$FLAG" ] && ok "frozen past 10 s: freeze.flag written while it lasts" || no "no freeze.flag during a 14 s freeze"
sleep 5
[ ! -f "$FLAG" ] && ok "the window answered again: the flag is gone" || no "freeze.flag stayed after the freeze ended"
[ "$(reports 'ui-freeze-10s-minor')" = "1" ] && ok "admin got ui-freeze-10s-minor once" || { no "ui-freeze-10s-minor reported $(reports 'ui-freeze-10s-minor') times"; grep CLIENT-ERROR "$OUT" | cut -c1-200; }

cmd "freezemain 30"; sleep 14
[ -f "$FLAG" ] && ok "frozen again: flag written" || no "no flag on the second freeze"
kill -9 $PID 2>/dev/null; sleep 1
[ -f "$FLAG" ] && ok "killed while frozen: the flag is left for the next launch" || no "the flag vanished with the killed app"
launch; sleep 10
[ "$(reports 'previous-run-froze')" = "1" ] && ok "the next launch reported previous-run-froze once" || no "previous-run-froze reported $(reports 'previous-run-froze') times"
[ ! -f "$FLAG" ] && ok "and removed the flag" || no "the flag is still there after the next launch"
cmd quitapp; gone || { no "the app did not quit"; kill $PID 2>/dev/null; }
[ ! -f "$FLAG" ] && ok "a clean quit leaves no flag" || no "a flag was left by a clean quit"
grep "^CLIENT-ERROR" "$OUT" | grep -qi "example.test\|@\|/Users/" && no "a report carries an account, an email or a path" || ok "no account, email or path in the reports"
kill $MOCK 2>/dev/null
[ $fail -eq 0 ] && echo "FREEZE: all checks passed" || echo "FREEZE: FAILED"
exit $fail
