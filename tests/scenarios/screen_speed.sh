#!/bin/bash
# How long a screen read takes, key press to first answer word, in the REAL app (a Debug build) against the
# fake server. Runs F9 (main screen), F8 (this screen) and a watch-mode question several times each and prints
# every "LATENCY: screen first word" line plus the median of each. A stand-in picture is used for the screen.
#   screen_speed.sh <path-to-Debug-InterviewCopilot.app> [picture.png] [rounds]
# Debug builds only. Kills only its own copy of the app, never another worktree's test app.
# Fails (exit 1) when a read that sent words also encoded a picture (the encode is the wait it removed), when a
# read did not answer, or when the app died.
APP="$1"; IMG="${2:-/tmp/glass/screenlab/screen.png}"; N="${3:-5}"
[ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
# Run a copy outside any ".../Debug/InterviewCopilot.app" path, so another test's pkill cannot end this run.
RUN=/tmp/glass/screenlab/run; rm -rf "$RUN"; mkdir -p "$RUN"; ditto "$APP" "$RUN/InterviewCopilot.app"
BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
[ -f "$IMG" ] || { echo "no picture at $IMG"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
LOG=/tmp/glass/screenlab/app.log; : > "$LOG"
WORK=/tmp/glass/screenlab; DATA=$WORK/data-speed
PORT=$((18700 + RANDOM % 200))
rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"
echo '{"listeningMode":"manual","screenAnswers":true}' > "$DATA/settings.json"
pkill -f "$BIN" 2>/dev/null; sleep 1
python3 "$HERE/mock_backend.py" screen-lab $PORT >$WORK/mock-speed.out 2>&1 & MOCK=$!; sleep 1
L=$(wc -l < "$LOG")
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_SCREEN_IMAGE="$IMG" REPLYSIS_LOG_FILE="$LOG" \
  "$BIN" >/dev/null 2>&1 & PID=$!
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
sleep 9
cmd start; sleep 3
for i in $(seq 1 $N); do cmd screen; sleep 4; done
for i in $(seq 1 $N); do cmd screenwin; sleep 4; done
cmd micseen; sleep 6
for i in $(seq 1 $N); do cmd "ask Can you solve this problem on my screen?"; sleep 6; done
cmd dump; sleep 1
fail=0
kill -0 $PID 2>/dev/null && echo "  PASS  the app is still running" || { echo "  FAIL  the app died"; fail=1; }
T=$(sed -n "$((L+1)),\$p" "$LOG")
reads=$(echo "$T" | grep -c "LATENCY: screen first word")
[ "$reads" -ge $((N * 2)) ] && echo "  PASS  $reads screen reads answered" || { echo "  FAIL  only $reads of at least $((N * 2)) screen reads answered"; fail=1; }
# Between the key and the request of a words read, no picture is encoded ("Screen capture: N bytes PNG|JPEG").
enc=$(echo "$T" | awk '/Screen analysis triggered|FLOWSCRIPT: ask/{open=1; e=0} /Screen capture: [0-9]+ bytes/{if(open)e=1} /Screen captured: 0 bytes, words instead/{if(open&&e)n++; open=0} END{print n+0}')
[ "$enc" -eq 0 ] && echo "  PASS  a read that sends words encodes no picture" || { echo "  FAIL  $enc reads that sent words encoded a picture first"; fail=1; }
r=$(echo "$T" | grep -n "text reader ready" | head -1 | cut -d: -f1); f=$(echo "$T" | grep -n "Screen analysis triggered" | head -1 | cut -d: -f1)
[ -n "$r" ] && [ -n "$f" ] && [ "$r" -lt "$f" ] && echo "  PASS  the text reader was loaded at Start, before the first read" || { echo "  FAIL  the text reader was not loaded before the first read"; fail=1; }
echo "$T" | grep -q "FLOWSTATE: .*answer='From your screen" && echo "  PASS  the last answer is on screen" || { echo "  FAIL  the last answer is not on screen"; fail=1; }
echo "$T" | grep -E "LATENCY: screen|SCREEN: (nothing was sent|using the capture|question carries|slow line)|Screen captured" | sed 's/^\[[0-9:.]*\] //' | cut -c1-200
echo "-- first word, ms (F9 x$N, F8 x$N, watch x$N):"
echo "$T" | grep -oE "screen first word [0-9.]+s" | grep -oE "[0-9.]+" | awk '{printf "%d ", $1*1000} END {print ""}'
echo "-- server saw:"; grep -E 'REQ POST .*analyze-screen' $WORK/mock-speed.out | grep -oE "kinds': \[[^]]*\]|body_kb': [0-9.]+" | paste - - | sort | uniq -c
pkill -f "$BIN" 2>/dev/null; kill $MOCK 2>/dev/null
exit $fail
