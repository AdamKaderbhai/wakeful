#!/bin/sh
# Remove Wakeful completely and put normal sleep back.
#
# Removes: the app, its start-at-login entry and the sudoers rule.
# Keeps:   your settings (~/.wakeful.json) and log (~/Library/Logs/wakeful.log);
#          delete those by hand if you want.

LABEL="com.wakeful.app"

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null
osascript -e "quit app id \"$LABEL\"" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/$LABEL.plist"
rm -rf /Applications/Wakeful.app

# Normal sleep back, then remove the rule (asks for your password).
sudo /usr/bin/pmset -a disablesleep 0
sudo rm -f /etc/sudoers.d/wakeful

echo "Wakeful removed. Normal sleep is back."
