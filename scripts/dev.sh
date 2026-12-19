#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/NotchRelay.app"
DEV_LOG="/tmp/notchrelay-dev.log"

GREEN='\033[0;32m'
CYAN='\033[0;36m'
YELLOW='\033[0;33m'
RESET='\033[0m'

info() { printf "${CYAN}==>${RESET} %s\n" "$*"; }
ok()   { printf "${GREEN}✓${RESET} %s\n" "$*"; }
warn() { printf "${YELLOW}!${RESET} %s\n" "$*"; }

usage() {
  cat <<'EOF'
NotchRelay fast local testing & hot-reload helper

Usage:
  ./scripts/dev.sh [mode]

Modes:
  app (default)  Fast incremental rebuild (Go + Swift debug) and relaunch NotchRelay.app
  demo           Fast rebuild and launch NotchRelay.app directly in Demo Mode (NOTCHRELAY_DEMO=1)
  cli            Run Go vet + race tests + live CLI smoke checks (ls / usage / demo)
  all            Full pre-PR verification (Go tests + CLI smoke + macOS release build)
  stop           Stop any running NotchRelay instance
  help           Show this help message

Tips:
  - Equivalent Makefile shortcuts: `make dev`, `make dev-demo`, `make verify`
  - Dev app logs are written to /tmp/notchrelay-dev.log
EOF
}

build_core() {
  info "Building Go core CLI (dist/notchrelay)..."
  mkdir -p "$DIST_DIR"
  (cd "$ROOT_DIR/core" && go build -o "$DIST_DIR/notchrelay" ./cmd/notchrelay)
  ok "Built $DIST_DIR/notchrelay"
}

test_core() {
  info "Running Go vet + unit tests (-race)..."
  (cd "$ROOT_DIR/core" && go vet ./... && go test -race -count=1 ./...)
  ok "All Go packages passed"
}

smoke_cli() {
  build_core
  info "CLI smoke check: notchrelay ls --limit 5"
  "$DIST_DIR/notchrelay" ls --limit 5
  echo ""
  info "CLI smoke check: notchrelay usage --window 5h"
  "$DIST_DIR/notchrelay" usage --window 5h
  echo ""
  info "CLI smoke check: notchrelay usage --demo"
  "$DIST_DIR/notchrelay" usage --demo
  ok "CLI smoke checks completed"
}

stop_app() {
  if pkill -x NotchRelay 2>/dev/null; then
    sleep 0.2
    ok "Stopped running NotchRelay"
  fi
  pkill -x NotchRelayLiveExtension 2>/dev/null || true
}

# Fast incremental .app assembly (debug Swift build + reuses existing AppIcon.icns)
fast_build_app() {
  build_core
  info "Building SwiftUI app (incremental debug)..."
  (cd "$ROOT_DIR/macos" && swift build -c debug)
  local swift_bin
  swift_bin="$(cd "$ROOT_DIR/macos" && swift build -c debug --show-bin-path)/NotchRelayApp"

  mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
  cp "$swift_bin" "$APP_DIR/Contents/MacOS/NotchRelay"
  cp "$DIST_DIR/notchrelay" "$APP_DIR/Contents/Resources/notchrelay"
  chmod +x "$APP_DIR/Contents/MacOS/NotchRelay" "$APP_DIR/Contents/Resources/notchrelay"

  if [ ! -f "$APP_DIR/Contents/Info.plist" ]; then
    cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>NotchRelay</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>io.github.yaoogo.NotchRelay</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>NotchRelay</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.3.0-dev</string>
    <key>CFBundleSupportedPlatforms</key>
    <array>
        <string>MacOSX</string>
    </array>
    <key>CFBundleVersion</key>
    <string>300</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST
  fi
  if [ -x "$ROOT_DIR/scripts/build-live-activity.sh" ]; then
    "$ROOT_DIR/scripts/build-live-activity.sh" "$APP_DIR" debug
  fi
  ok "Updated $APP_DIR"
}

launch_app() {
  local demo_mode="${1:-0}"
  stop_app
  if [ "$demo_mode" = "1" ]; then
    info "Launching NotchRelay in Demo Mode (logs: $DEV_LOG)..."
    open -n -a "$APP_DIR" --env NOTCHRELAY_DEMO=1
  else
    info "Launching NotchRelay (logs: $DEV_LOG)..."
    open -n -a "$APP_DIR"
  fi
  sleep 0.6
  if pgrep -x NotchRelay >/dev/null 2>&1; then
    ok "NotchRelay is running (PID $(pgrep -x NotchRelay | head -n 1))"
  else
    warn "NotchRelay exited unexpectedly — check $DEV_LOG"
    cat "$DEV_LOG" || true
    exit 1
  fi
}

MODE="${1:-app}"
case "$MODE" in
  app|fast)
    fast_build_app
    launch_app 0
    ;;
  demo)
    fast_build_app
    launch_app 1
    ;;
  cli)
    test_core
    smoke_cli
    ;;
  all|verify)
    test_core
    smoke_cli
    info "Running full macOS release build (scripts/build-app.sh)..."
    "$ROOT_DIR/scripts/build-app.sh"
    ok "Full pre-PR verification passed!"
    ;;
  stop)
    stop_app
    ;;
  help|-h|--help)
    usage
    ;;
  *)
    warn "Unknown mode: $MODE"
    usage
    exit 1
    ;;
esac
