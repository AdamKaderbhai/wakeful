#!/bin/sh
# One-time setup: let Wakeful turn lid-closed sleep on and off without a password.
#
# Changing this setting needs admin rights, and a background app has no way to type
# your password. This adds a sudoers rule that allows exactly two commands, and nothing else:
#     /usr/bin/pmset -a disablesleep 0
#     /usr/bin/pmset -a disablesleep 1
#
# You'll be asked for your password once. To undo: scripts/uninstall.sh

set -e
RULE="$(id -un) ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
TMP="$(mktemp)"
echo "$RULE" > "$TMP"

# visudo checks the syntax first, so a typo can never lock you out of sudo.
visudo -cf "$TMP" >/dev/null
sudo install -m 440 -o root -g wheel "$TMP" /etc/sudoers.d/wakeful
rm -f "$TMP"

if sudo -n /usr/bin/pmset -a disablesleep 0 2>/dev/null; then
  echo "Done. Wakeful can now control lid-closed sleep."
else
  echo "The rule was installed but doesn't seem to work. Check /etc/sudoers.d/wakeful." >&2
  exit 1
fi
