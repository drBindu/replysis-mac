#!/bin/bash
# Hold-and-go (Windows MAC_CATCHUP 2026-11-29): Auto asks for the answer at the first end signal, the server holds it until go.
# Runs the REAL app (a Debug build, invisible) against the fake server. Auto needs a live speech engine, which the fake server
# cannot give, so the flow command "earlyask <question>" does what Auto does when it hears that question end, and "ask <question>"
# then sends the question the way every answer is sent. Checked on the fake server's side (what was charged, held, released) and
# in the app's log (PREFETCH lines) and diary (answer_shown early=true/false).
#   A. a server that holds: same question -> one charge, go 200, the held answer is shown, early=true
#      a different question -> the early one is dropped and refunded, the real one asked normally, early=false
#      at most 6 early requests a minute
#   B. the first two go requests 404 (the go overtook its request): retried 150 ms apart, the held answer is used
#   C. every go 404s: asked the normal way, the held one refunded, the answer still shown
#   D. a server without X-Answer-Hold (not deployed yet): nothing is asked early, answers exactly as before
#   E. fewer than 3 answers left: nothing is asked early
#   early_ask.sh <path-to-Debug-InterviewCopilot.app>
APP="$1"; BIN="$APP/Contents/MacOS/InterviewCopilot"
[ -x "$BIN" ] || { echo "no app at $APP"; exit 1; }
HERE="$(cd "$(dirname "$0")" && pwd)"
fail=0; ok(){ echo "  PASS  $1"; }; no(){ echo "  FAIL  $1"; fail=1; }
mkdir -p /tmp/glass/lab
# Only this build's copies: other test runs on this Mac use other builds.
pkill -f "/tmp/glass/dd-speed/Build/Products/Debug/InterviewCopilot.app/Contents/MacOS" 2>/dev/null; sleep 1

launch(){  # launch <label> <env for the mock...>
  local label="$1"; shift
  PORT=$((22500 + RANDOM % 90)); DATA=/tmp/glass/lab/data-earlyask-$label; OUT=/tmp/glass/lab/mock-earlyask-$label.out
  rm -rf "$DATA"; mkdir -p "$DATA"; touch "$DATA/onboarding_seen"
  echo '{"listeningMode":"manual"}' > "$DATA/settings.json"
  env "$@" python3 "$HERE/mock_backend.py" healthy-credits $PORT > "$OUT" 2>&1 & MOCK=$!; sleep 1
  APPOUT=/tmp/glass/lab/app-earlyask-$label.out
  env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale REPLYSIS_TEST_USER=early-user \
    REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch "$BIN" > "$APPOUT" 2>&1 & PID=$!
  sleep 10
  cmd micseen; cmd start; sleep 4
  # A first answer the normal way: the sign in is refreshed and the balance known, as in a real interview.
  cmd "ask What is a mutex?"; sleep 6
}
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
# The app's own log lines, from its standard output (a Debug build prints each one): the shared log file in ~/Library/Logs
# is written by every test copy on this Mac at once. Printed output reaches the file when the app quits, so the app's side
# is checked after finish.
applog(){ cat "$APPOUT"; }
asks(){ grep -c '^REQ POST /api/v1/interview/ask -> 200' "$OUT"; }
finish(){ cmd quitapp; for i in $(seq 1 50); do kill -0 $PID 2>/dev/null || break; sleep 0.1; done; kill $PID 2>/dev/null; sleep 0.3; kill $MOCK 2>/dev/null; }

echo "A. a server that holds early answers"
launch hold MOCK_HOLD=1
cmd holdstate; sleep 1
B1=$(asks)
cmd "earlyask What is a semaphore?"; sleep 0.5; cmd "ask What is a semaphore?"; sleep 5
A1=$(asks); cmd dump; sleep 1
cmd "earlyask What is a deadlock?"; sleep 0.5; cmd "ask What is a race condition?"; sleep 5
A2=$(asks)
# Five more in one go (one write, so none is lost between the app reading the command file and removing it).
printf 'earlyask What is a heap?\nearlyask What is a stack?\nearlyask What is a queue?\nearlyask What is a trie?\nearlyask What is a graph?\n' >> "$DATA/flow.cmd"
sleep 2
cmd "ask What is a graph?"; sleep 14   # the diary is sent every 10 s
finish
applog | grep -q "server holds early answers=true" && ok "the warm-up ping's X-Answer-Hold was seen" || no "the app did not see X-Answer-Hold"
[ "$A1" = "$((B1 + 1))" ] && ok "same question: one request, charged once" || no "same question: $((A1 - B1)) requests"
grep -q '^GO id=.* -> 200 auth=fresh' "$OUT" && grep -q '^HELD-RELEASED' "$OUT" && [ "$(grep -c 'held id=' "$OUT")" -ge 1 ] \
  && ok "the early request carried X-Answer-Hold, go was said with the sign in, the held answer was released" || no "hold or go missing: $(grep -E 'held|GO|HELD' "$OUT" | tr '\n' ' ')"
applog | grep -q "PREFETCH: used the request asked" && ok "the answer came from the early request" || no "the early request was not used"
applog | grep "FLOWSTATE: step" | head -1 | grep -q "answer='Q: What is a semaphore? .*test answer" && ok "the answer is on screen" || no "no answer on screen: $(applog | grep 'FLOWSTATE: step' | head -1 | cut -c1-200)"
applog | grep -q "PREFETCH: early request dropped after [0-9]*ms: the question sent was different" && ok "a different question drops the early request" || no "the early request was not dropped"
[ "$(grep -c '^HELD-EXPIRED .* refunded' "$OUT")" -ge 1 ] && ok "the dropped early answer was refunded by the server (no go)" || no "the dropped early answer was not refunded"
[ "$(grep -c '^GO id=' "$OUT")" = "1" ] && ok "no go for a dropped one" || no "a go was said for a dropped question"
[ "$A2" = "$((A1 + 2))" ] && ok "the real question was asked the normal way" || no "requests: $((A2 - A1))"
# A burst drops each one before the next (often before it even reached the server, which is then never charged).
N=$(applog | grep -c "PREFETCH: asked early")
[ "$N" = "6" ] && applog | grep -q "PREFETCH: not asked early" && ok "at most 6 early requests a minute (the 7th was not made)" || no "$N early requests in a minute"
H=$(grep -c 'held id=' "$OUT"); R=$(grep -c '^HELD-RELEASED' "$OUT"); E=$(grep -c '^HELD-EXPIRED .* refunded' "$OUT")
[ "$E" = "$((H - R))" ] && ok "every early answer that was not used was refunded ($E of $H held)" || no "$E refunded, $H held, $R used"
RAW=$(grep '^ACTIVITY-RAW' "$OUT")
echo "$RAW" | grep -q '"early":true' && echo "$RAW" | grep -q '"early":false' && ok "answer_shown says early true and false" || no "answer_shown has no early prop: $(echo "$RAW" | grep -o '"event":"answer_shown"[^}]*}' | head -2)"

echo "B. the go overtakes its request twice"
launch go404twice MOCK_HOLD=1 MOCK_GO_404=2
B1=$(asks)
cmd "earlyask What is a semaphore?"; sleep 0.5; cmd "ask What is a semaphore?"; sleep 5
A1=$(asks)
finish
[ "$(grep -c '^GO id=.* -> 404' "$OUT")" = "2" ] && grep -q '^GO id=.* -> 200' "$OUT" && ok "a go answered 404 is tried twice more" || no "go retries: $(grep '^GO' "$OUT" | tr '\n' ' ')"
[ "$A1" = "$((B1 + 1))" ] && grep -q '^HELD-RELEASED' "$OUT" && applog | grep -q "PREFETCH: used the request asked" && ok "the held answer was used, charged once" || no "not used after the retries"

echo "C. every go 404s"
launch go404 MOCK_HOLD=1 MOCK_GO_404=9
B1=$(asks)
cmd "earlyask What is a semaphore?"; sleep 0.5; cmd "ask What is a semaphore?"; sleep 6
A1=$(asks); cmd dump; sleep 1
finish
[ "$(grep -c '^GO id=.* -> 404' "$OUT")" = "3" ] && ok "go tried three times in all" || no "go tries: $(grep -c '^GO' "$OUT")"
applog | grep -q "PREFETCH: the early answer was no longer held; asking the normal way" && [ "$A1" = "$((B1 + 2))" ] \
  && ok "asked the normal way" || no "not asked again: $((A1 - B1)) requests"
grep -q '^HELD-EXPIRED .* refunded' "$OUT" && ok "the held one was refunded" || no "the held one was not refunded"
applog | grep "FLOWSTATE: step" | tail -1 | grep -q "answer='Q: What is a semaphore? .*test answer" && ok "the answer is on screen" || no "no answer on screen: $(applog | grep 'FLOWSTATE: step' | tail -1 | cut -c1-200)"

echo "D. a server that does not hold (not deployed yet)"
launch nohold
cmd holdstate; sleep 1
B1=$(asks)
cmd "earlyask What is a semaphore?"; sleep 0.5; cmd "ask What is a semaphore?"; sleep 5
A1=$(asks); cmd dump; sleep 1
finish
applog | grep -q "server holds early answers=false" && ok "no X-Answer-Hold, so the app knows the server does not hold" || no "hold state wrong"
! applog | grep -q "PREFETCH: asked early" && ! grep -q 'held id=\|^GO ' "$OUT" && [ "$A1" = "$((B1 + 1))" ] \
  && ok "nothing asked early: one normal request, no X-Answer-Hold, no go" || no "requests: $((A1 - B1)), $(grep -E 'held|GO' "$OUT" | head -2)"
applog | grep "FLOWSTATE: step" | tail -1 | grep -q "answer='Q: What is a semaphore? .*test answer" && ok "answered exactly as before" || no "no answer on screen"

echo "E. fewer than 3 answers left"
launch low MOCK_HOLD=1 MOCK_CREDITS=15
cmd "earlyask What is a semaphore?"; sleep 1
finish
applog | grep -q "PREFETCH: not asked early (fewer than 3 answers left" && ! grep -q 'held id=' "$OUT" && ok "not asked early with 2 answers left" || no "asked early with 2 answers left"

[ $fail -eq 0 ] && echo "EARLY ASK: all checks passed" || echo "EARLY ASK: FAILED"
exit $fail
