#!/bin/zsh
# Builds Sotto and installs it in /Applications, replacing the copy there. The library is not touched.
set -euo pipefail

ROOT="${0:A:h:h}"
"$ROOT/scripts/build-app.sh"

if pgrep -xq Sotto; then
    echo "Quitting Sotto"
    osascript -e 'tell application id "com.stephenmelsom.sotto" to quit' || true
    for _ in {1..20}; do pgrep -xq Sotto || break; sleep 0.25; done
    # It may be recording, so don't force it.
    pgrep -xq Sotto && { echo "error: Sotto is still running; quit it and try again" >&2; exit 1; }
fi

rm -rf /Applications/Sotto.app
ditto "$ROOT/.build/Sotto.app" /Applications/Sotto.app
echo "Installed /Applications/Sotto.app"
