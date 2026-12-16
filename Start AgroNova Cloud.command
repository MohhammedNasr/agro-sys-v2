#!/bin/zsh
set -eu
cd "${0:A:h}"
native_app="$HOME/Applications/AgroNova.app"
if [[ ${1:-} != --web && -d "$native_app" ]]; then
  exec open "$native_app"
fi
config_file=config/hosted.json
if [[ -s .local/hosted/client.json ]]; then
  config_file=.local/hosted/client.json
fi
if [[ ${1:-} != --web ]]; then
  exec flutter run -d macos --dart-define-from-file="$config_file" \
    --dart-define=KIOSK_WEB_URL=http://127.0.0.1:55540/kiosk/
fi
build_dir=.local/hosted/web
base_url=http://127.0.0.1:55540
if [[ ! -s $build_dir/index.html ]]; then
  flutter build web --release --no-web-resources-cdn \
    --dart-define-from-file="$config_file" --output="$build_dir"
fi
running_build() {
  curl --silent --fail --max-time 2 "$base_url/version.json" | cmp -s - "$build_dir/version.json" &&
    curl --silent --fail --max-time 2 "$base_url/main.dart.js" | cmp -s - "$build_dir/main.dart.js"
}
if running_build; then
  open "$base_url"
  exit 0
fi
python3 -m http.server 55540 --bind 127.0.0.1 --directory "$build_dir" &
server_pid=$!
trap 'kill "$server_pid" 2>/dev/null || true' EXIT
for attempt in {1..40}; do
  kill -0 "$server_pid" 2>/dev/null || { print -u2 'تعذّر تشغيل نسخة السحابة على المنفذ 55540.'; exit 1; }
  if running_build; then
    open "$base_url"
    wait "$server_pid"
    exit 0
  fi
  sleep 0.2
done
print -u2 'تعذّر فتح نسخة AgroNova المتصلة بالسحابة.'
exit 1
