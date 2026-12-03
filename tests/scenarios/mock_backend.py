#!/usr/bin/env python3
"""A fake Replysis server that plays ONE account situation, so the real Mac app can be run
against it and checked for what the person actually sees. Python port of the Windows
tests/scenarios/mock-backend.mjs (same scenarios, same reasons), because this Mac has no Node.

    python3 mock_backend.py <scenario> <port> [start_delay_seconds]

Loopback only. Logs one line per request:  REQ GET /api/v1/stt/key -> 402 auth=stale
"""
import gzip, json, os, sys, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer as HTTPServer

START = time.time()
scenario = sys.argv[1] if len(sys.argv) > 1 else "healthy-credits"
port = int(sys.argv[2]) if len(sys.argv) > 2 else 18081
delay = float(sys.argv[3]) if len(sys.argv) > 3 else 0.0
FRESH = "Bearer fresh-token"
key_requests = 0
credit_requests = 0
live_credits = None

def woke(h):   # a stale token is refused; a fresh one gets a real answer (fair use)
    return (402, {"error": "fair use", "reason": "audio-limit"}, {}) if h.headers.get("Authorization") == FRESH \
        else (401, {"error": "Invalid or missing token"}, {})

S = {
    "wake-token-rejected": dict(credits=55, minutes=0, key=woke),
    "wake-token-expired":  dict(credits=55, minutes=0, key=woke),
    "no-listening": dict(credits=55, minutes=0,  key=lambda h: (402, {"error": "fair use", "reason": "audio-limit"}, {})),
    "no-credits":   dict(credits=0,  minutes=30, key=lambda h: (402, {"error": "No credits remaining"}, {})),
    "signed-out":   dict(credits=55, minutes=30, key=lambda h: (401, {"error": "Invalid or missing token"}, {})),
    "service-down": dict(credits=55, minutes=30, key=lambda h: (503, {"error": "Speech service not configured on server"}, {})),
    "provider-busy":dict(credits=55, minutes=30, key=lambda h: (502, {"error": "Speechmatics rejected the mint"}, {})),
    "rate-limited": dict(credits=55, minutes=30, key=lambda h: (429, {"error": "Too many token requests."}, {"Retry-After": "60"})),
    "refused-then-rate-limited": dict(credits=55, minutes=0,
        key=lambda h: (402, {"error": "fair use", "reason": "audio-limit"}, {}) if key_requests == 1
        else (429, {"error": "Too many"}, {"Retry-After": "15"})),
    "healthy-credits": dict(credits=55, minutes=30, key=lambda h: (200, {"key": "", "expiresIn": 3600}, {})),
    # A brand-new Free account: 25 credits, which is 5 answers, once. Answers are charged and
    # refused at zero, as the real server does.
    "new-free-user": dict(credits=25, minutes=30, key=lambda h: (200, {"key": "", "expiresIn": 3600}, {})),
    # The balance request fails twice (a poor connection at launch), then works. The app must say
    # "checking", not "no answers left", and must ask again by itself.
    "credits-flaky": dict(credits=55, minutes=30, key=lambda h: (200, {"key": "", "expiresIn": 3600}, {})),
    # The screen path: /screen-cache keeps pictures and words, /analyze-screen answers in the SAY THIS /
    # DETAIL shape (the part to say first, the code later). MOCK_UPLINK_KBPS slows every request body to that
    # many KB a second, which is how a weak hotspot is imitated on loopback (the real one measured 66).
    # The saved sign-in is old and has to be refreshed before the window can open. The refresh service is not
    # reachable yet (a hotspot still joining) or refuses the saved sign-in. Run with REPLYSIS_TEST_SESSION=aged.
    "token-down":    dict(credits=55, minutes=30, key=lambda h: (200, {"key": "", "expiresIn": 3600}, {})),
    "token-refused": dict(credits=55, minutes=30, key=lambda h: (200, {"key": "", "expiresIn": 3600}, {})),
    # The speech key request answers with a (fake) key, so the real app starts the real speech engine, which
    # then cannot sign in anywhere. Used to watch the engine's life: one at a time, restarted on wake, gone on quit.
    "engine-lab": dict(credits=500, minutes=30, key=lambda h: (200, {"key": "fake-key-for-lifecycle-test", "expiresIn": 3600}, {})),
    # The speech key service is down for the first 10 seconds, then back. The app must have its key within a few
    # seconds of the server coming back, not a minute later (owner, 2026-10-20: "it has to be ready anytime").
    "key-down-then-back": dict(credits=55, minutes=30, key=lambda h: (503, {"error": "down"}, {}) if time.time() - START < 10
        else (200, {"key": "fake-key-for-lifecycle-test", "expiresIn": 3600}, {})),
    # Speech key works, except while the file named by MOCK_KEYDOWN_FILE exists (no Wi-Fi just after a wake).
    "wake-lab": dict(credits=55, minutes=30, key=lambda h: (503, {"error": "down"}, {}) if os.path.exists(os.environ.get("MOCK_KEYDOWN_FILE", "/nonexistent"))
        else (200, {"key": "fake-key-for-lifecycle-test", "expiresIn": 3600}, {})),
    "screen-lab": dict(credits=500, minutes=30, key=lambda h: (200, {"key": "", "expiresIn": 3600}, {})),
}
if scenario not in S:
    print("unknown scenario", scenario, list(S), file=sys.stderr); sys.exit(2)
s = S[scenario]


KBPS = float(os.environ.get("MOCK_UPLINK_KBPS") or 0)
# Hold-and-go (Windows MAC_CATCHUP 2026-11-29). MOCK_HOLD=1 plays a server that holds early answers: the warm-up ping
# (HEAD /api/v1/resume/status) answers with header X-Answer-Hold, an /ask carrying X-Answer-Hold: <id> is charged and held,
# writing nothing, until POST /api/v1/interview/ask/go with the same id; with no go for 3 s it ends with nothing written and
# the charge refunded. MOCK_GO_404=n answers the first n go requests 404 (a go that overtook its early request).
HOLD = os.environ.get("MOCK_HOLD") == "1"
held = {}             # hold id -> threading.Event, set by the go
go_requests = 0
stash = {}            # id -> ("picture"|"words", bytes_or_text)
asks = []             # one dict per /analyze-screen, for the test to read back
next_id = 0
lock = threading.Lock()

def read_body(h):
    """The request body, read no faster than the imitated uplink carries it."""
    n = int(h.headers.get("Content-Length") or 0)
    if not n: return b""
    out = _slow_read(h, n)
    # The real server reads a gzip body; so does this one.
    if (h.headers.get("Content-Encoding") or "").lower() == "gzip":
        try: return gzip.decompress(out)
        except Exception: return out
    return out

def _slow_read(h, n):
    if KBPS <= 0: return h.rfile.read(n)
    out = b""
    chunk = 4096
    while len(out) < n:
        piece = h.rfile.read(min(chunk, n - len(out)))
        if not piece: break
        out += piece
        time.sleep(len(piece) / (KBPS * 1024))
    return out

SCREEN_ANSWER_SPOKEN = ["SAY THIS\n", "I ", "would ", "use ", "a ", "hash ", "map ", "to ", "store ", "each ", "number's ", "index, ",
                        "so ", "one ", "pass ", "finds ", "the ", "pair. ", "That ", "gives ", "me ", "linear ", "time. "]
SCREEN_ANSWER_CODE = ["\n\nDETAIL\n```python\n", "def two_sum(nums, target):\n", "    seen = {}\n", "    for i, n in enumerate(nums):\n",
                      "        if target - n in seen:\n", "            return [seen[target - n], i]\n", "        seen[n] = i\n", "```\n\n",
                      "Time: O(n)\n", "Space: O(n)\n\n", "SCREEN NOTES\nLeetCode, Two Sum, Python3 editor, Run and Submit buttons\n"]

class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def parse_request(self):
        # One line per request with the two labels the app must send to our own server (Windows 1.0.31 item 28).
        ok = super().parse_request()
        if ok:
            print(f"HDR {self.command} {self.path.split('?')[0]} platform={self.headers.get('X-App-Platform')} version={self.headers.get('X-App-Version')}", flush=True)
        return ok
    def _do(self):
        global key_requests, credit_requests, live_credits
        if live_credits is None: live_credits = s["credits"]
        url = self.path.split("?")[0]
        status, body, headers = 200, {}, {}
        if url == "/token":
            if scenario == "token-down": status, body = 503, {"error": "unavailable"}
            elif scenario == "token-refused": status, body = 400, {"error": {"message": "TOKEN_EXPIRED"}}
            else: body = {"id_token": "fresh-token", "refresh_token": "refresh-2", "expires_in": "3600"}
        elif url == "/api/v1/stt/key":
            key_requests += 1
            if scenario == "wake-lab" and os.environ.get("MOCK_KEYDOWN_MODE") == "offline" and os.path.exists(os.environ.get("MOCK_KEYDOWN_FILE", "/nonexistent")):
                # No Wi-Fi yet: the request never gets an answer. Drop the connection, as a dead network does.
                print("REQ GET /api/v1/stt/key -> dropped (offline)", flush=True); self.close_connection = True
                try: self.connection.shutdown(2)
                except Exception: pass
                return
            status, body, headers = s["key"](self)
        elif url == "/api/v1/interview/credits":
            credit_requests += 1
            if scenario == "credits-flaky" and credit_requests <= 2:
                status, body = 503, {"error": "temporarily unavailable"}
            else:
                if os.environ.get("MOCK_CREDITS") and credit_requests == 1: live_credits = int(os.environ["MOCK_CREDITS"])
                body = {"credits": live_credits, "plan": os.environ.get("MOCK_PLAN", "free"), "isUnlimited": False}
                if os.environ.get("MOCK_MINUTES"): body["minutesBalance"] = int(os.environ["MOCK_MINUTES"])   # India, pay by the minute (item 57)
                if os.environ.get("MOCK_TRIAL") == "1": body["trial"] = True   # the 3 day free trial: plan "pro", trial true (MAC_HANDOFF_2026-10-27)
        elif url == "/api/v1/interview/screen-cache" and self.command == "POST":
            raw = read_body(self)
            try: obj = json.loads(raw or b"{}")
            except Exception: obj = {}
            global next_id
            if obj.get("image"):
                with lock: next_id += 1; sid = "img-%d" % next_id; stash[sid] = ("picture", len(obj["image"]))
                status, body = 200, {"imageId": sid}
                print(f"REQ POST {url} -> 200 picture {len(raw)//1024} KB id={sid}", flush=True)
            elif obj.get("text"):
                with lock: next_id += 1; sid = "txt-%d" % next_id; stash[sid] = ("words", obj["text"])
                status, body = 200, {"imageId": sid}
                print(f"REQ POST {url} -> 200 words {len(obj['text'])} chars id={sid}", flush=True)
            else:
                # The line test: a body with no image. The real server answers 400 and keeps nothing.
                status, body = 400, {"error": "image missing"}
                print(f"REQ POST {url} -> 400 line test {len(raw)//1024} KB", flush=True)
        elif url == "/api/v1/interview/analyze-screen" and self.command == "POST":
            t0 = time.time()
            raw = read_body(self)
            try: obj = json.loads(raw or b"{}")
            except Exception: obj = {}
            prompt = obj.get("prompt") or ""
            q = ""
            if "THE QUESTION:" in prompt:
                tail = prompt.split("THE QUESTION:", 1)[1]
                q = tail.split("\n\nAnswer in this shape", 1)[0].strip()
            kinds = []
            ids = obj.get("imageIds") or []
            missing = [i for i in ids if i not in stash]
            for i in ids:
                if i in stash: kinds.append(stash.pop(i)[0])
            if obj.get("image"): kinds.append("inline-picture")
            if obj.get("screenText"): kinds.append("inline-words")
            ask = dict(question=q, has_question_marker="THE QUESTION:" in prompt, nothing_asked_shape=("NOTHING ASKED" in prompt), notice_line=("Notice period: 30 days" in prompt), offers_line=("Other offers: Have an offer in hand" in prompt), work_auth_line=("Work authorization" in prompt), ids=ids, kinds=kinds, missing=missing,
                       body_kb=round(len(raw)/1024, 1), words=sum(len(stash_text) for stash_text in [obj.get("screenText") or ""]))
            with lock: asks.append(ask)
            if missing or not kinds:
                print(f"REQ POST {url} -> 400 {ask}", flush=True)
                status, body = 400, {"error": "imageId was unknown, expired, already used, or not yours"}
            elif live_credits < 5:
                status, body = 402, {"error": "No credits remaining"}
            else:
                live_credits -= 5
                print(f"REQ POST {url} -> 200 {ask}", flush=True)
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.end_headers()
                def chunk(text):
                    self.wfile.write(("data: " + json.dumps({"choices": [{"delta": {"content": text}}]}) + "\n\n").encode()); self.wfile.flush()
                if os.environ.get("MOCK_FIRST_DELAY"): time.sleep(float(os.environ["MOCK_FIRST_DELAY"]))   # a slow model: the app waits and thinks
                # The real server reads a view sent ahead when it arrives (read=ahead) and anything sent with the question
                # when the question comes (read=now, 1.0 to 1.6 s on a coding screen, Windows 2026-12-01). MOCK_READ_NOW_MS
                # charges that read to every picture or text that came with the question and none to a view sent ahead.
                if os.environ.get("MOCK_READ_NOW_MS") and any(k.startswith("inline") for k in kinds):
                    time.sleep(float(os.environ["MOCK_READ_NOW_MS"]) / 1000)
                # The usage chunk some providers send first: no "choices" at all.
                self.wfile.write(b'data: {"usage":{"prompt_tokens":1}}\n\n'); self.wfile.flush()
                time.sleep(0.12)
                if os.environ.get("MOCK_SCREEN_NOTHING"):
                    # A screen with no question on it: the model writes the two lines of the NOTHING ASKED shape (then the notes, which are never shown).
                    for w in ["NOTHING ASKED\n", "A chat window about testing the app.", "\n\nSCREEN NOTES\n", "Chat, input box, send button"]:
                        chunk(w); time.sleep(0.02)
                    self.wfile.write(b"data: [DONE]\n\n"); self.wfile.flush()
                    return
                if os.environ.get("MOCK_SCREEN_NEED"):
                    # The problem runs past the bottom of the screen: one sentence, then NEED and what is missing.
                    for w in ["SAY THIS\n", "Let me scroll down and read the constraints before I answer.", "\n\nNEED\n", "The constraints section."]:
                        chunk(w); time.sleep(0.02)
                    self.wfile.write(b"data: [DONE]\n\n"); self.wfile.flush()
                    return
                for w in SCREEN_ANSWER_SPOKEN: chunk(w); time.sleep(0.015)
                time.sleep(0.5)    # the code is written later than the part to say
                for c in SCREEN_ANSWER_CODE: chunk(c); time.sleep(0.03)
                chunk("Let me know if you want me to walk through it. ")
                self.wfile.write(b"data: [DONE]\n\n"); self.wfile.flush()
                return
        elif url == "/api/v1/resume/status":
            # The warm-up ping. HEAD: headers only, never a body.
            self.send_response(200)
            if HOLD: self.send_header("X-Answer-Hold", "1")
            self.send_header("Content-Length", "0")
            self.end_headers()
            print(f"REQ {self.command} {url} -> 200 hold={'yes' if HOLD else 'no'}", flush=True)
            return
        elif url == "/api/v1/interview/ask/go" and self.command == "POST":
            global go_requests
            go_requests += 1
            hid = self.headers.get("X-Answer-Hold") or ""
            ev = held.get(hid)
            if go_requests <= int(os.environ.get("MOCK_GO_404") or 0) or ev is None or ev.is_set():
                status = 404
            else:
                ev.set(); status = 200
            print(f"GO id={hid[:8]} -> {status} auth={'fresh' if self.headers.get('Authorization') == FRESH else 'other'}", flush=True)
            self.send_response(status)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        elif url == "/__asks":
            body = asks
        elif url == "/api/v1/interview/ask" and self.command == "POST":
            n = int(self.headers.get("Content-Length") or 0)
            raw_ask = self.rfile.read(n) if n else b""
            try:
                import gzip
                text_ask = (gzip.decompress(raw_ask) if raw_ask[:2] == b"\x1f\x8b" else raw_ask).decode("utf-8", "replace")
            except Exception:
                text_ask = raw_ask.decode("utf-8", "replace")
            # what the screening answers did to the prompt (Windows MAC_CATCHUP item 56): India's notice period and offers stand where work authorization stands
            if os.environ.get("MOCK_SECRET"): print(f"ASK-SECRET seen={os.environ['MOCK_SECRET'] in text_ask}", flush=True)
            print(f"ASK-PROMPT notice={'Notice period: 30 days' in text_ask} offers={'Other offers: Have an offer in hand' in text_ask} "
                  f"auth={'Work authorization' in text_ask}", flush=True)
            # Bought minutes pay for the answer while there are any (the real server charges minutes first).
            if live_credits < 5 and not int(os.environ.get("MOCK_MINUTES") or 0):
                status, body = 402, {"error": "No credits remaining"}
            else:
                live_credits -= 5
                hid = self.headers.get("X-Answer-Hold") if HOLD else None
                print(f"REQ POST {url} -> 200 (charged 5, {live_credits} left){' held id=' + hid[:8] if hid else ''}", flush=True)
                if hid:
                    ev = threading.Event(); held[hid] = ev
                    released = ev.wait(3.0)
                    if not released:
                        ev.set()   # a late go finds nothing
                        live_credits += 5
                        print(f"HELD-EXPIRED id={hid[:8]} refunded ({live_credits} left)", flush=True)
                        self.send_response(200)
                        self.send_header("Content-Type", "text/event-stream")
                        self.end_headers()
                        try: self.wfile.write(b"data: [DONE]\n\n"); self.wfile.flush()
                        except Exception: pass
                        return
                    print(f"HELD-RELEASED id={hid[:8]}", flush=True)
                self.send_response(200)
                self.send_header("Content-Type", "text/event-stream")
                self.send_header("Cache-Control", "no-cache")
                self.end_headers()
                words = ["That", " is", " a", " test", " answer", " from", " the", " fake", " server."]
                # A spoken answer of realistic length, paced like a model: MOCK_ASK_WORDS words, 30 ms apart.
                words += [" word%d" % i for i in range(int(os.environ.get("MOCK_ASK_WORDS") or 0))]
                words += [" Let", " me", " know", " if", " you", " want", " more", " detail."]
                for word in words:
                    self.wfile.write(('data: {"choices":[{"delta":{"content":"%s"}}]}\n\n' % word).encode()); self.wfile.flush()
                    if os.environ.get("MOCK_ASK_WORDS"): time.sleep(0.03)
                self.wfile.write(b"data: [DONE]\n\n"); self.wfile.flush()
                return
        elif url == "/api/v1/usage/listening":
            body = {"remainingMinutes": s["minutes"], "usedMinutes": 15 - s["minutes"]}
            if os.environ.get("MOCK_MINUTES"): body["minutesBalance"] = int(os.environ["MOCK_MINUTES"])
        elif url == "/api/v1/companion/laptop" and self.command == "POST":
            # The phone Companion (Windows 2026-10-25): log what the laptop reports; MOCK_PHONES phones watch; a command waits in
            # MOCK_COMMAND_FILE ("stop" or "answer") and is handed out once.
            raw = read_body(self) or b""
            print(f"COMPANION {raw.decode('utf-8', 'replace')[:120]} auth={'yes' if (self.headers.get('Authorization') or '').startswith('Bearer ') else 'no'}", flush=True)
            command = ""
            cf = os.environ.get("MOCK_COMMAND_FILE")
            if cf and os.path.exists(cf):
                command = open(cf).read().strip(); os.remove(cf)
            body = {"phones": int(os.environ.get("MOCK_PHONES") or 0), "command": command}
        elif url == "/api/referral":
            # Invite a friend (Windows 2026-10-21): the website answers this person's link.
            print(f"REFERRAL auth={'yes' if (self.headers.get('Authorization') or '').startswith('Bearer ') else 'no'}", flush=True)
            body = {"link": "https://replysis.com/r/TEST123"}
        elif url == "/api/minutes" and self.command == "POST":
            # the website's auto add (Windows item 57): MOCK_MINUTES_ADD=approval answers like a bank that wants the person to approve
            raw = read_body(self) or b""
            print(f"MINUTES-ADD {raw.decode('utf-8', 'replace')[:60]} auth={'yes' if (self.headers.get('Authorization') or '').startswith('Bearer ') else 'no'}", flush=True)
            if os.environ.get("MOCK_MINUTES_ADD") == "approval":
                body = {"added": 0, "needsApproval": True, "url": "https://checkout.stripe.com/c/pay/test_session"}
            elif os.environ.get("MOCK_MINUTES_ADD") == "added":
                body = {"added": 15}
            else:
                body = {"added": 0, "reason": "auto add is off"}
        elif url == "/health":
            body = {"ok": True}
        elif url == "/api/geo":
            body = {"country": os.environ.get("MOCK_COUNTRY") or "US"}
        elif url == "/api/v1/diagnostics/client-error" and self.command == "POST":
            # A problem report from the app (Windows MAC_CATCHUP, 2026-10-19): version, os, source, type "Problem.<kind>", a short message.
            raw = read_body(self) or b""
            try: report = json.loads(raw.decode() or "{}")
            except Exception: report = {}
            print(f"CLIENT-ERROR type={report.get('type')} source={report.get('source')} platform={self.headers.get('X-App-Platform')} "
                  f"message={str(report.get('message'))[:160]!r} keys={sorted(report.keys())}", flush=True)
            if "INPUT device list:" in str(report.get('detail')):
                print("CLIENT-ERROR-INPUTS " + str(report.get('detail')).split("INPUT device list:", 1)[1].split(" | ")[0][:200], flush=True)
            self.send_response(204)
            self.end_headers()
            return
        elif url == "/api/v1/activity" and self.command == "POST":
            # The activity diary (CHANNEL 2026-11-14): {"events":[...]}, at most 200, a Bearer token and the two labels, answered 204.
            # One summary line and the raw body (ACTIVITY-RAW) so a test can check what was in it, and that no text was.
            # MOCK_ACTIVITY_STATUS=404 plays a server that has no such endpoint yet.
            raw = read_body(self) or b""
            auth = self.headers.get("Authorization") or ""
            try: events = json.loads(raw.decode() or "{}").get("events", [])
            except Exception: events = []
            forced = int(os.environ.get("MOCK_ACTIVITY_STATUS") or 0)
            status = forced or (204 if auth == FRESH else 401)
            print(f"ACTIVITY n={len(events)} events={','.join(str(e.get('event')) for e in events)} status={status} "
                  f"auth={'fresh' if auth == FRESH else 'other'} platform={self.headers.get('X-App-Platform')} version={self.headers.get('X-App-Version')} "
                  f"sessions={','.join(sorted({str(e.get('session_id')) for e in events}))} apps={','.join(sorted({str(e.get('app')) for e in events}))} "
                  f"vs={','.join(sorted({str(e.get('v')) for e in events}))} keys={','.join(sorted({k for e in events for k in e}))} at={time.time():.3f}", flush=True)
            print("ACTIVITY-RAW " + raw.decode("utf-8", "replace"), flush=True)
            self.send_response(status)
            self.end_headers()
            return
        elif url == "/api/v1/presence" and self.command in ("POST", "DELETE"):
            # The "this app is open" ping (POST, once a minute and at once when a session starts or stops, ?listening=1 while one runs) and
            # the message sent when the app quits (DELETE). A Bearer token, no body, answered 204 (Windows 1.0.31 item 29).
            raw = read_body(self)
            auth = self.headers.get("Authorization") or ""
            query = self.path.split("?", 1)[1] if "?" in self.path else ""
            kind = "fresh" if auth == FRESH else ("stale" if auth.startswith("Bearer ") and len(auth) > 7 else "missing")
            print(f"PRESENCE {self.command} listening={'yes' if 'listening=1' in query else 'no'} auth={kind} "
                  f"status={204 if kind == 'fresh' else 401} body={len(raw or b'')} platform={self.headers.get('X-App-Platform')} version={self.headers.get('X-App-Version')} at={time.time():.3f}", flush=True)
            if self.command == "DELETE" and os.environ.get("MOCK_PRESENCE_DELAY"): time.sleep(float(os.environ["MOCK_PRESENCE_DELAY"]))
            # Like the real server: a token it does not accept is a 401 and changes nothing
            self.send_response(204 if kind == "fresh" else 401)
            self.end_headers()
            return
        extra = (" auth=" + ("fresh" if self.headers.get("Authorization") == FRESH else "stale/none")) if url == "/api/v1/stt/key" else ""
        print(f"REQ {self.command} {url} -> {status}{extra}", flush=True)
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        for k, v in headers.items(): self.send_header(k, v)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers(); self.wfile.write(data)
    do_GET = do_POST = do_HEAD = do_DELETE = _do

if delay > 0:
    time.sleep(delay)   # "network late": nothing is listening for the first N seconds
print(f"READY {scenario} on {port}", flush=True)
HTTPServer(("127.0.0.1", port), H).serve_forever()
