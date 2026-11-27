# Wakeful

**A lightweight Mac menu bar app that keeps your Mac awake with the lid closed while Claude is running, so you can keep using it from your phone, and lets it sleep when the battery gets low or it gets too hot.**

macOS puts a MacBook to sleep the moment you close the lid, and any remote session goes with it. Even `caffeinate` and Claude's own "keep awake" setting can't stop lid-closed sleep. Wakeful can, but only while it's needed, and with guards so a closed Mac in a bag doesn't overheat or drain to zero.

> Wakeful is an independent project. It is not made by or affiliated with Anthropic.

## Features

- **Lid-closed awake, only when needed.** Blocks sleep while the apps you choose are running: the Claude desktop app and Claude Code by default, plus any app you add.
- **Battery guard.** On battery below your limit (20% by default), it lets the Mac sleep.
- **Heat guard.** Reads macOS's thermal state. At *Critical*, or *Hot* for 2 minutes, it lets the Mac sleep.
- **Internet recovery.** Checks every 2 minutes that the Mac can reach Claude. After a minute offline it turns Wi-Fi off and on to rejoin your saved network (at most once every 5 minutes).
- **Sleeps for real with the lid shut.** When it stops blocking sleep with the lid closed, it puts the Mac to sleep right away instead of leaving it half-awake.
- **Fails safe.** Quitting restores normal sleep, and a small guardian process restores it even if the app crashes or is force-quit.
- **Starts at login, restarts after crashes**, using a standard macOS launchd agent.
- **Tiny.** About 220 KB on disk, ~30 MB of memory, ~0% CPU. Written in Swift, no dependencies.

## Requirements

- macOS 13 or later
- Apple's Command Line Tools to build (`xcode-select --install`). Full Xcode isn't needed.
- An admin account (for the one-time permission step)

## Install

```bash
git clone https://github.com/AdamKaderbhai/wakeful.git
cd wakeful
make permissions   # one-time, asks for your password (see "Permissions" below)
make install       # builds the app, copies it to /Applications and starts it
```

Look for the **sun** (keeping the Mac awake) or **moon** (normal sleep) in your menu bar. If it's hidden behind the notch, open Wakeful from Applications or Spotlight and the menu pops up at your mouse.

Turn on **Start at Login** in the menu so it runs by itself.

## Using it

Click the menu bar icon:

| Item | What it does |
|---|---|
| Status lines | Whether the Mac is being kept awake and why, battery, heat, internet |
| Keep awake while these run | Your watched apps: ● running, ○ not running. Hover one to stop watching it |
| Add App | Claude apps, other open apps, or **Choose Other App…** |
| Pause / Resume | Temporarily give normal sleep back |
| Sleep below N% battery | The battery guard level |
| Start at Login | Run at login and restart after crashes |
| Quit Wakeful | Stops it and restores normal sleep |

| Icon | Meaning |
|---|---|
| ☀ sun | Keeping the Mac awake, lid can be closed |
| ☾ moon | Normal sleep |
| 🌡 thermometer | Mac is hot |
| ⏸ pause | Paused |
| ⚠ triangle | Can't change sleep settings (run `make permissions`) |

## How it works

Every 60 seconds, and instantly when an app opens or quits or the heat level changes, Wakeful decides:

```
paused?                       → allow sleep
too hot?                      → allow sleep
none of your apps running?    → allow sleep
on battery below the limit?   → allow sleep
otherwise                     → block lid-closed sleep
```

It applies the decision with `pmset -a disablesleep 1/0`, the only macOS setting that can block lid-closed sleep. If it just allowed sleep and the lid is closed, it also runs `pmset sleepnow`.

Settings live in `~/.wakeful.json` and the log in `~/Library/Logs/wakeful.log`.

## Permissions

`pmset disablesleep` needs admin rights, and a background app can't type your password. `make permissions` installs a sudoers rule at `/etc/sudoers.d/wakeful` that lets your user run exactly two commands without a password:

```
/usr/bin/pmset -a disablesleep 0
/usr/bin/pmset -a disablesleep 1
```

Nothing else is allowed. The rule is syntax-checked with `visudo` before it's installed.

## Safety

- A Mac running with the lid closed in a bag gets warm. The heat guard is a safety net, not a guarantee, so a desk or a ventilated spot is best.
- Check the state anytime with `make status` (`SleepDisabled 1` means lid-closed sleep is blocked).
- If anything ever leaves sleep blocked: `sudo pmset -a disablesleep 0`.

## Uninstall

```bash
make uninstall
```

This removes the app, the login item and the sudoers rule, and restores normal sleep. Your settings and log are kept; delete `~/.wakeful.json` and `~/Library/Logs/wakeful.log` if you want them gone.

## Project layout

```
app/           Swift source of the menu bar app
  Sources/     main, MenuBar, Monitor, System, LoginItem, Config, Shared
  Info.plist
scripts/       build.sh, setup-permissions.sh, uninstall.sh
prototype/     the original Python version, kept for reference
Makefile       make build | install | permissions | uninstall | status
```

## License

[MIT](LICENSE)
