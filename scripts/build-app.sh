#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="BladeDock"
BUNDLE_ID="com.vicentecruz.bladedock"
INSTALL_DIR="/Applications"
RESTART=false

for arg in "$@"; do
  case "$arg" in
    --restart)
      RESTART=true
      ;;
    -h|--help)
      echo "Usage: $0 [--restart] [install-dir]"
      exit 0
      ;;
    -*)
      echo "Error: unknown option: $arg" >&2
      echo "Usage: $0 [--restart] [install-dir]" >&2
      exit 1
      ;;
    *)
      INSTALL_DIR="$arg"
      ;;
  esac
done

INSTALL_DIR="${INSTALL_DIR%/}"
APP_BUNDLE="${INSTALL_DIR}/${APP_NAME}.app"
APP_EXEC="${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

find_running_pids() {
  ps -axo pid=,comm= | awk -v target="$APP_EXEC" '
    {
      pid = $1
      sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if ($0 == target) print pid
    }
  '
}

cd "$ROOT_DIR"

echo "Building ${APP_NAME} (release)..."
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

RUNNING_PIDS="$(find_running_pids | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
if [[ -n "$RUNNING_PIDS" && "$RESTART" == true ]]; then
  echo "Stopping running ${APP_NAME} (PID ${RUNNING_PIDS})..."
  # shellcheck disable=SC2086
  kill -TERM $RUNNING_PIDS 2>/dev/null || true
  for _ in $(seq 1 50); do
    if [[ -z "$(find_running_pids)" ]]; then
      break
    fi
    sleep 0.1
  done
  STILL_RUNNING="$(find_running_pids | tr '\n' ' ' | sed 's/[[:space:]]*$//')"
  if [[ -n "$STILL_RUNNING" ]]; then
    echo "Error: ${APP_NAME} (PID ${STILL_RUNNING}) did not exit within 5s. Quit it manually and re-run." >&2
    exit 1
  fi
fi

echo "Packaging ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "$BIN_PATH" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
</dict>
</plist>
EOF

SIGN_IDENTITY="${BLADEDOCK_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')}"
if [[ -n "$SIGN_IDENTITY" ]]; then
  echo "Signing ${APP_BUNDLE} with ${SIGN_IDENTITY}..."
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
else
  echo "Ad-hoc signing ${APP_BUNDLE}..."
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "Done: ${APP_BUNDLE}"

if [[ "$RESTART" == true ]]; then
  echo "Launching ${APP_BUNDLE}..."
  open "$APP_BUNDLE"
elif [[ -n "$RUNNING_PIDS" ]]; then
  echo "" >&2
  echo "Warning: ${APP_NAME} (PID ${RUNNING_PIDS}) is still running the previous binary." >&2
  echo "macOS Local Network privacy blocks outgoing probes after an in-place bundle replacement." >&2
  echo "Quit and reopen ${APP_BUNDLE} (or re-run with --restart)." >&2
fi
