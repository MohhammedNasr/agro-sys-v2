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
// Only rebuild the offline station cache when its own resources change.
const hash = require('node:crypto').createHash('sha256');
function hashFile(path) {
  hash.update(path + '\0');
  hash.update(fs.readFileSync(dir + path));
}
function hashDirectory(path) {
  for (const name of fs.readdirSync(dir + path).sort()) {
    const child = path + '/' + name;
    if (fs.statSync(dir + child).isDirectory()) hashDirectory(child);
    else hashFile(child);
  }
}
hashDirectory('kiosk');
hashFile('assets/assets/fonts/noto-sans-arabic-ui/NotoSansArabicUI.ttf');
hashFile('icons/Icon-192.png');
hashFile('icons/Icon-512.png');
const worker = fs.readFileSync(dir + 'kiosk/sw.js', 'utf8');
const versionedWorker = worker.replace(/const cacheName = "[^"]+";/,
  'const cacheName = "agronova-site-kiosk-' + hash.digest('hex').slice(0, 24) + '";');
if (versionedWorker === worker) throw Error('Missing kiosk cache marker');
fs.writeFileSync(dir + 'kiosk/sw.js', versionedWorker);
JS
