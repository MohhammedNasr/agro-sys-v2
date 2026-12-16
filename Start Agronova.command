#!/bin/zsh
cd "$(dirname "$0")" || exit 1
if curl -fsS --max-time 2 http://127.0.0.1:55460/auth/v1/health >/dev/null && [[ -f .local/first-login.txt ]]; then
  open http://127.0.0.1:55460
  open -a TextEdit .local/first-login.txt
else
  exec python3 tool/preview_macos.py
fi
