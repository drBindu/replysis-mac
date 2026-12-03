#!/bin/bash
# A whole-screen key read (F9 here, Windows' F8) answers from the view already sent ahead while watching, but only when the
# screen still shows it (Windows bf17938, 2026-12-02). Runs the REAL app (a Debug build) against the fake server, which charges
# a read of 1.2 s to anything sent with the question and none to a view sent ahead (MOCK_READ_NOW_MS), as the live server does.
#   screen_ahead.sh <path-to-Debug-InterviewCopilot.app> [picture.png] [rounds]
# 1. N presses on a still screen, each after the view went ahead: prints the first word times and what the server got.
# 2. One press right after a word was typed on the screen (the view sent ahead is a word out of date): it must be read fresh.
# Debug builds only. Runs its own copy of the app from its own folder, with its own data folder under /tmp/glass.
APP="$1"; IMG="${2:-/tmp/glass/screenlab/screen.png}"; N="${3:-4}"
[ -x "$APP/Contents/MacOS/InterviewCopilot" ] || { echo "no app at $APP"; exit 2; }
[ -f "$IMG" ] || { echo "no picture at $IMG"; exit 2; }
HERE="$(cd "$(dirname "$0")" && pwd)"
WORK=/tmp/glass/screen-ahead; RUN=$WORK/run; DATA=$WORK/data
rm -rf "$RUN" "$DATA"; mkdir -p "$RUN" "$DATA"; ditto "$APP" "$RUN/InterviewCopilot.app"
BIN="$RUN/InterviewCopilot.app/Contents/MacOS/InterviewCopilot"
touch "$DATA/onboarding_seen"
echo '{"listeningMode":"manual","screenAnswers":true}' > "$DATA/settings.json"
SHOT=$WORK/screen.png; cp "$IMG" "$SHOT"
# The same screen with one short line typed on it ("return best" in 14 point code, at the picture's own scale).
xcrun swift - "$IMG" "$WORK/typed.png" <<'SWIFT' || { echo "could not make the typed picture"; exit 2; }
import AppKit
let a = CommandLine.arguments
guard let src = NSImage(contentsOfFile: a[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { exit(1) }
let ctx = CGContext(data: nil, width: src.width, height: src.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.draw(src, in: CGRect(x: 0, y: 0, width: src.width, height: src.height))
let scale = CGFloat(src.width) / 1440   // a Retina picture has two pixels to the point
let font = CTFontCreateWithName("Menlo" as CFString, 14 * scale, nil)
let line = CTLineCreateWithAttributedString(NSAttributedString(string: "return best", attributes: [.font: font, .foregroundColor: CGColor(gray: 0.1, alpha: 1)]))
ctx.textPosition = CGPoint(x: CGFloat(src.width) / 3, y: CGFloat(src.height) / 2)
CTLineDraw(line, ctx)
let out = NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
try! out.write(to: URL(fileURLWithPath: a[2]))
SWIFT
LOG=$WORK/app.log; : > "$LOG"
PORT=$((18900 + RANDOM % 90))
pkill -f "$BIN" 2>/dev/null; sleep 1
MOCK_READ_NOW_MS=1200 python3 "$HERE/mock_backend.py" screen-lab $PORT >$WORK/mock.out 2>&1 & MOCK=$!; sleep 1
env REPLYSIS_BACKEND_URL=http://127.0.0.1:$PORT REPLYSIS_TOKEN_URL=http://127.0.0.1:$PORT/token REPLYSIS_TEST_SESSION=stale \
  REPLYSIS_DATA_DIR="$DATA" REPLYSIS_HEADLESS=1 REPLYSIS_FLOW_SCRIPT=watch REPLYSIS_SCREEN_IMAGE="$SHOT" REPLYSIS_LOG_FILE="$LOG" \
  REPLYSIS_LINE=fast "$BIN" >/dev/null 2>&1 & PID=$!
cmd(){ echo "$1" >> "$DATA/flow.cmd"; }
sleep 9
cmd start; sleep 2
# While not listening the screen goes ahead every 15 s, so each press waits for the next view to go up.
for i in $(seq 1 $N); do cmd micseen; sleep 17; cmd screen; sleep 4; done
cmd micseen; sleep 17
cp "$WORK/typed.png" "$SHOT"; sleep 0.5; cmd screen; sleep 5
cmd dump; sleep 1
fail=0
kill -0 $PID 2>/dev/null && echo "  PASS  the app is still running" || { echo "  FAIL  the app died"; fail=1; }
reads=$(grep -c "LATENCY: screen first word" "$LOG")
[ "$reads" -ge $((N + 1)) ] && echo "  PASS  $reads screen reads answered" || { echo "  FAIL  only $reads of $((N + 1)) screen reads answered"; fail=1; }
last=$(grep -E "REQ POST .*analyze-screen" $WORK/mock.out | tail -1)
echo "$last" | grep -q "inline" && echo "  PASS  the press after a typed word was read fresh, not answered from the view a word out of date" \
  || { echo "  FAIL  the press after a typed word was answered from the view sent ahead: $last" | cut -c1-220; fail=1; }
grep -E "LATENCY: screen|SCREEN: (key read|nothing was sent|question carries|uploaded ahead)" "$LOG" | sed 's/^\[[0-9:.]*\] //' | cut -c1-210
echo "-- first word, ms (still screen x$N, then the typed word):"
grep -oE "screen first word [0-9.]+s" "$LOG" | grep -oE "[0-9.]+" | awk '{printf "%d ", $1*1000} END {print ""}'
echo "-- server saw:"; grep -E 'REQ POST .*analyze-screen' $WORK/mock.out | grep -oE "kinds': \[[^]]*\]" | uniq -c
pkill -f "$BIN" 2>/dev/null; kill $MOCK 2>/dev/null
exit $fail
