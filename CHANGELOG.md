# Changelog

## 1.0.0

First release of the native menu bar app.

- Menu bar app written in Swift (~220 KB, no dependencies), replacing the Python window app.
- Keeps the Mac awake with the lid closed while chosen apps run; watches Claude and Claude Code by default.
- Battery guard (default 20%).
- Heat guard: lets the Mac sleep at Critical, or Hot for 2 minutes.
- Internet recovery: restarts Wi-Fi after a minute offline, at most every 5 minutes.
- Puts the Mac to sleep right away when it stops blocking sleep with the lid closed.
- Guardian process restores normal sleep after a crash or force-quit.
- Start at login, with automatic restart after crashes.
- `make` targets for build, install, permissions, uninstall and status.

## 0.1.0

- Python prototype with a pywebview window (now in `prototype/`).
