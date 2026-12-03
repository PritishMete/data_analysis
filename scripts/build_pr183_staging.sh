#!/usr/bin/env bash
set -euo pipefail
app=https://codex-auth-turnstile-challen.insightflow-3e8.pages.dev
site_key=0x4AAAAAAGeHaiGEUq97WkOE
case "$MODE" in
  compile-only)
    API=https://backend.invalid
    AUTH=https://auth.invalid
    PUBLIC_KEY=sb_publishable_compile_only
    GOOGLE=compile-only.apps.googleusercontent.com
    ;;
  acceptance)
    : "${API:?isolated backend required}" "${AUTH:?isolated Auth required}" "${PUBLIC_KEY:?staging public key required}" "${GOOGLE:?staging OAuth client required}"
    if [[ "$PUBLIC_KEY" == sb_publishable_compile_only || "$GOOGLE" == compile-only.apps.googleusercontent.com ]]; then
      echo 'Compile-only credentials cannot produce an acceptance artifact.' >&2
      exit 2
    fi
    ;;
  *) exit 2 ;;
esac
export API AUTH PUBLIC_KEY GOOGLE
python3 - <<'PY'
import os, re
from urllib.parse import urlsplit
for name in ("API", "AUTH"):
    url = urlsplit(os.environ[name])
    host = (url.hostname or "").lower().rstrip(".")
    forbidden = {"data-analysis-oajs.onrender.com", "insightflow-api.jaiphotoshoot.workers.dev", "zfdgwnipdyrpbardqoql.supabase.co", "xcnjauxmofqkwnpdazpj.supabase.co"}
    if (url.scheme != "https" or not host or host in forbidden or host.endswith(".pages.dev")
        or url.username is not None or url.password is not None or url.path not in ("", "/")
        or url.query or url.fragment or (os.environ["MODE"] == "acceptance" and host.endswith(".invalid"))):
        raise SystemExit("Invalid isolated service origin: " + name)
key = os.environ["PUBLIC_KEY"]
if not re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+", key):
    import base64, json
    try:
        _, payload, _ = key.split(".")
        claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        allowed = claims.get("role") == "anon" and claims.get("ref") not in {"zfdgwnipdyrpbardqoql", "xcnjauxmofqkwnpdazpj"}
    except (ValueError, AttributeError, UnicodeError):
        allowed = False
    if not allowed:
        raise SystemExit("Expected a public staging key")

if not re.fullmatch(r"[A-Za-z0-9-]+\.apps\.googleusercontent\.com", os.environ["GOOGLE"]):
    raise SystemExit("Invalid OAuth client ID")
PY
flutter pub get
flutter build web --release --no-wasm-dry-run --base-href / \
  --dart-define=INSIGHTFLOW_STAGING_BUILD=true \
  --dart-define=INSIGHTFLOW_CAPTCHA_ENABLED=true \
  --dart-define="INSIGHTFLOW_STAGING_APP_ORIGIN=$app" \
  --dart-define="INSIGHTFLOW_TURNSTILE_SITE_KEY=$site_key" \
  --dart-define="INSIGHTFLOW_SUPABASE_URL=$AUTH" \
  --dart-define="INSIGHTFLOW_SUPABASE_PUBLISHABLE_KEY=$PUBLIC_KEY" \
  --dart-define="INSIGHTFLOW_GOOGLE_WEB_CLIENT_ID=$GOOGLE" \
  --dart-define="INSIGHTFLOW_BACKEND_URL=$API"
cd build/web
sed -i "s/__INSIGHTFLOW_BUILD_COMMIT__/$REVISION/g; s/__INSIGHTFLOW_GOOGLE_WEB_CLIENT_ID__/$GOOGLE/g" index.html
grep -Fq "$REVISION" index.html
cp index.html 404.html
python3 - <<'PY'
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from urllib.request import urlopen
with ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=".")) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    for path, filename in [("/", "index.html"), ("/404.html", "index.html"), ("/main.dart.js", "main.dart.js"), ("/flutter_bootstrap.js", "flutter_bootstrap.js")]:
        with urlopen(f"http://127.0.0.1:{server.server_port}{path}", timeout=15) as response:
            data = response.read()
            if response.status != 200 or not data or data != Path(filename).read_bytes():
                raise SystemExit("Invalid served asset: " + path)
    server.shutdown()
PY
