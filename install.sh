#!/bin/bash
set -euo pipefail
cd "$(cd "$(dirname "$0")" && pwd)"
if [ "$(uname -s)" != Darwin ]; then
  echo "Mail Maid can only be installed on macOS." >&2
  exit 1
fi
if [ "$#" -ne 0 ]; then
  echo "Usage: ./install.sh (no automatic activation or scheduler flags)" >&2
  exit 1
fi
DEST="$HOME/Applications/Mail Maid.app"
if [ -e "$DEST" ]; then
  echo "Mail Maid already exists. Quit it and move the old app to Trash before reinstalling." >&2
  exit 1
fi
APP_PATH="$PWD/.build/Mail Maid.app" ./build-app.sh
mkdir -p "$HOME/Applications"
ditto "$PWD/.build/Mail Maid.app" "$DEST"
echo "Installed $DEST. Open it manually; no schedule or login job has been enabled."
