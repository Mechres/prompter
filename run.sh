#!/usr/bin/env bash
set -e
DIR="$(cd "$(dirname "$0")" && pwd)"
# Optional: ensure layer-shell plugin found
export QML_IMPORT_PATH=/usr/lib/qt6/qml:$QML_IMPORT_PATH
exec python3 "$DIR/main.py" "$@"
