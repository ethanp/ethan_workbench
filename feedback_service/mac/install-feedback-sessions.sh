#!/bin/bash
# Builds "Feedback Sessions.app" into ~/Applications and installs the launchd
# agent that keeps start-feedback-sessions.sh running through it. Idempotent.
set -euo pipefail

MAC_SCRIPTS="$(cd "$(dirname "$0")" && pwd)"
LABEL="com.ethan.feedback-sessions"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
APP_BUNDLE="$HOME/Applications/Feedback Sessions.app"
APP_EXECUTABLE="$APP_BUNDLE/Contents/MacOS/feedback_sessions"
LOG_FILE="$HOME/Library/Logs/feedback-sessions.log"

mkdir -p "$APP_BUNDLE/Contents/MacOS"
cp "$MAC_SCRIPTS/feedback_sessions/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
swiftc -O "$MAC_SCRIPTS/feedback_sessions/main.swift" -o "$APP_EXECUTABLE"
# Signed with a stable identity so the Local Network grant survives rebuilds.
codesign --force --sign "Apple Development" --identifier "$LABEL" "$APP_BUNDLE"

# Stopped first, so the check below cannot start a session alongside it.
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
# A loop can outlive its job: an app built before it shared its process group
# with the script left one behind at each bootout.
pkill -f '^/bin/bash .*/feedback_service/mac/start-feedback-sessions\.sh$' || true

# A launchd agent's first LAN connection is refused before macOS has a Local
# Network decision for the app; a LaunchServices launch asks for one.
echo "Checking once (allow Local Network access if asked)"
open -W -a "$APP_BUNDLE" --stdout "$LOG_FILE" --stderr "$LOG_FILE" \
  --args "$MAC_SCRIPTS/start-feedback-sessions.sh" --once || true

cat > "$PLIST" <<PLIST_END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>AssociatedBundleIdentifiers</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$APP_EXECUTABLE</string>
    <string>$MAC_SCRIPTS/start-feedback-sessions.sh</string>
  </array>
  <key>StartInterval</key>
  <integer>60</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardOutPath</key>
  <string>$LOG_FILE</string>
  <key>StandardErrorPath</key>
  <string>$LOG_FILE</string>
</dict>
</plist>
PLIST_END

launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Installed $LABEL. Log: $LOG_FILE"
