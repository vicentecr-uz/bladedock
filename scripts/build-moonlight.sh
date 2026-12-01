#!/usr/bin/env bash
# Builds Moonlight 6.2.0 with patches/moonlight-auto-fullscreen-resolution.patch and installs it.
# The patch lets the Automatic resolution setting switch the stream's shape without closing the window.
# Requires Xcode and Qt 6 (`brew install qt`). Replaces any existing Moonlight.app in the install directory.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MOONLIGHT_TAG="v6.2.0"
INSTALL_DIR="${1:-/Applications}"
APP_BUNDLE="${INSTALL_DIR}/Moonlight.app"
SRC_DIR="${ROOT_DIR}/.build/moonlight-qt"

command -v qmake6 >/dev/null || { echo "Error: qmake6 not found. Run: brew install qt" >&2; exit 1; }

rm -rf "$SRC_DIR"
git clone --depth 1 --branch "$MOONLIGHT_TAG" --recurse-submodules --shallow-submodules \
  https://github.com/moonlight-stream/moonlight-qt.git "$SRC_DIR"

cd "$SRC_DIR"
git apply "${ROOT_DIR}/patches/moonlight-auto-fullscreen-resolution.patch"
python3 setup-deps.py
qmake6 moonlight-qt.pro QMAKE_APPLE_DEVICE_ARCHS="$(uname -m)"
make release -j"$(sysctl -n hw.ncpu)"
macdeployqt app/Moonlight.app -qmldir=app/gui

echo "Installing ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
cp -R app/Moonlight.app "$APP_BUNDLE"

SIGN_IDENTITY="${BLADEDOCK_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}"
codesign --force --deep --sign "${SIGN_IDENTITY:--}" "$APP_BUNDLE"

echo "Done: ${APP_BUNDLE}"
