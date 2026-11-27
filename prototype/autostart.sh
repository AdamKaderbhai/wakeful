#!/bin/sh
# Start Wakeful at login and restart it if it crashes.
#
#   ./autostart.sh install     # set it up and start Wakeful now
#   ./autostart.sh start       # start it again after you closed the window
#   ./autostart.sh uninstall   # remove it (and stop Wakeful)
#   ./autostart.sh status      # is it loaded / running?
#
# Closing the Wakeful window on purpose stops it until your next login;
# only crashes trigger an automatic restart.

set -e
LABEL="com.wakeful.app"
DIR="$(cd "$(dirname "$0")" && pwd)"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/wakeful.log"
DOMAIN="gui/$(id -u)"

case "$1" in
  install)
    [ -x "$DIR/.venv/bin/python" ] || { echo "No .venv found. Run the Setup steps in the README first."; exit 1; }
    mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
    cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>                  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$DIR/.venv/bin/python</string>
    <string>$DIR/app.py</string>
  </array>
  <key>WorkingDirectory</key>       <string>$DIR</string>
  <!-- start at login -->
  <key>RunAtLoad</key>              <true/>
  <!-- restart only after a crash (non-zero exit); a normal window close exits 0 -->
  <key>KeepAlive</key>
  <dict><key>SuccessfulExit</key><false/></dict>
  <!-- wait at least 10s between restarts so a crash loop can't spin -->
  <key>ThrottleInterval</key>       <integer>10</integer>
  <key>LimitLoadToSessionType</key> <string>Aqua</string>
  <key>StandardOutPath</key>        <string>$LOG</string>
  <key>StandardErrorPath</key>      <string>$LOG</string>
</dict>
</plist>
EOF
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    launchctl bootstrap "$DOMAIN" "$PLIST"
    echo "Installed. Wakeful starts at login and restarts after crashes. Log: $LOG"
    ;;
  uninstall)
    launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
    rm -f "$PLIST"
    echo "Removed. Wakeful will no longer start at login."
    ;;
  start)
    launchctl kickstart "$DOMAIN/$LABEL" && echo "Started."
    ;;
  status)
    launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E "state =|pid =|last exit code" || echo "Not installed."
    ;;
  *)
    echo "Usage: $0 install | start | uninstall | status"; exit 1
    ;;
esac
