#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Pin the hosted toolchain to the same SDK as the local release.
if [[ -z "${FLUTTER_SDK:-}" ]]; then
  sdk_dir="$(mktemp -d)"
  git clone --quiet --depth 1 --branch 3.41.4 https://github.com/flutter/flutter.git "$sdk_dir"
  FLUTTER_SDK="$sdk_dir"
fi
expected=ff37bef603469fb030f2b72995ab929ccfc227f0
[[ "$(git -C "$FLUTTER_SDK" rev-parse HEAD)" == "$expected" ]] || { echo "Expected Flutter 3.41.4" >&2; exit 1; }
export CI=true FLUTTER_SUPPRESS_ANALYTICS=true
"$FLUTTER_SDK/bin/flutter" pub get --enforce-lockfile
"$FLUTTER_SDK/bin/flutter" build web --no-pub --release --no-web-resources-cdn --dart-define-from-file=config/hosted.json

revision="${VERCEL_GIT_COMMIT_SHA:-$(git rev-parse HEAD)}"
[[ "$revision" =~ ^[0-9a-f]{40}$ ]]
node - "$revision" <<'JS'
const fs = require('node:fs');
const revision = process.argv[2];
const dir = 'build/web/';
const html = fs.readFileSync(dir + 'index.html', 'utf8');
if (!html.includes('__AGRONOVA_RELEASE__')) throw Error('Missing release marker');
fs.writeFileSync(dir + 'index.html', html.replace('__AGRONOVA_RELEASE__', revision));
fs.writeFileSync(dir + 'release.json', JSON.stringify({revision}) + '\n');
// A change to any cached station asset must trigger installation of a fresh
// worker. CacheStorage and the station's offline IndexedDB queue are separate.
const worker = fs.readFileSync(dir + 'kiosk/sw.js', 'utf8');
fs.writeFileSync(dir + 'kiosk/sw.js', worker.replace(/const cacheName = "[^"]+";/,
  'const cacheName = "agronova-site-kiosk-' + revision + '";'));
JS
