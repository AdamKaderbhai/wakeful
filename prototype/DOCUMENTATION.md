# Wakeful Documentation

Wakeful keeps my Mac awake, even with the lid closed, but only while apps I choose are running.
When none of those apps are running, or the battery drops below a limit I set, normal sleep comes back on its own.

---

## Table of contents

1. [Why this exists](#why-this-exists)
2. [How it works](#how-it-works)
3. [Project structure](#project-structure)
4. [Setup](#setup)
5. [The password / sudoers rule explained](#the-password--sudoers-rule-explained)
6. [Running the app](#running-the-app)
7. [Using the app](#using-the-app)
8. [Code walkthrough](#code-walkthrough)
9. [Troubleshooting](#troubleshooting)
10. [Safety notes](#safety-notes)
11. [Uninstalling](#uninstalling)
12. [Ideas for later](#ideas-for-later)

---

## Why this exists

A MacBook goes to sleep when you close the lid, and Wi-Fi drops with it. Even `caffeinate` can't stop that.
Apps like Amphetamine solve it, but I wanted to build it myself and understand how it actually works.

The one command that can block lid-closed sleep is:

```bash
sudo pmset -a disablesleep 1   # stay awake, even with the lid closed
sudo pmset -a disablesleep 0   # back to normal
```

Wakeful is basically a smart switch around that command. It flips it on when an app I care about
(like Claude) is running, and flips it off when it isn't.

---

## How it works

```
 ┌────────────────────────┐        window.pywebview.api.*        ┌──────────────────────────┐
 │  Front end             │  ─────────────────────────────────▶  │  Python backend (app.py) │
 │  ui/index.html         │  ◀─────────────────────────────────  │                          │
 │  (HTML / CSS / JS)     │          state as JSON               │  Monitor thread          │
 └────────────────────────┘                                      │   every 10 seconds:      │
                                                                 │   1. ps        → apps    │
                                                                 │   2. pmset -g batt       │
                                                                 │   3. decide awake/sleep  │
                                                                 │   4. sudo pmset ...      │
                                                                 └──────────────────────────┘
```

Every 10 seconds the backend:

1. **Checks running apps** with `ps -axo comm=`, which lists the executable path of every process.
2. **Checks the battery** with `pmset -g batt`.
3. **Decides** whether the Mac should stay awake:
   - Paused? Let it sleep.
   - None of my apps running? Let it sleep.
   - On battery and below my limit? Let it sleep.
   - Otherwise, stay awake.
4. **Flips the setting** with `sudo -n pmset -a disablesleep 0/1`, but only when the decision changes.

The front end asks the backend for the current state every 2 seconds and redraws itself.

---

## Project structure

```
wakeful/
├── app.py              # backend: monitoring loop + API for the front end
├── ui/
│   └── index.html      # front end: layout, styles, and JavaScript in one file
├── requirements.txt    # Python packages (just pywebview)
├── README.md           # quick start
├── DOCUMENTATION.md    # this file
└── .venv/              # virtual environment (created during setup)
```

Settings are saved outside the project at `~/.wakeful.json`, so they survive if I move or rebuild the project.

---

## Setup

### 1. Create a virtual environment and install dependencies

```bash
cd ~/Personal_Projects/wakeful
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

| Command | What it does |
|---|---|
| `python3 -m venv .venv` | Creates a private Python environment in `.venv` so this project's packages don't touch Anaconda or my Jupyter setup |
| `source .venv/bin/activate` | Switches the current Terminal into that environment. The prompt shows `(.venv)` |
| `pip install -r requirements.txt` | Installs everything listed in `requirements.txt` (pywebview, plus the `pyobjc` packages it needs to make native Mac windows) |

### 2. Add the sudoers rule

```bash
echo "$USER ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" > /tmp/wakeful
visudo -cf /tmp/wakeful && sudo install -m 440 -o root -g wheel /tmp/wakeful /etc/sudoers.d/wakeful
```

The next section explains what this does and why it's needed.

### 3. Test the rule

```bash
sudo -n /usr/bin/pmset -a disablesleep 0 && echo "rule works"
```

If it prints `rule works`, the app has everything it needs.

---

## The password / sudoers rule explained

### Why `pmset` needs a password

macOS separates normal actions from **admin actions**. Changing how the whole Mac sleeps affects the
entire system, so it's an admin action. `sudo` ("superuser do") runs a command as admin, and macOS asks
for my password to prove it's really me. This stops random apps or scripts from quietly changing system settings.

### Why the app can't just ask for it

Wakeful flips sleep on and off by itself in the background, whenever an app opens or closes, even when
I'm not at the laptop. Nobody is there to type a password at that moment, so the permission has to be approved ahead of time.

### What the rule actually says

The file `/etc/sudoers.d/wakeful` contains one line:

```
your-username ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
```

| Part | Meaning |
|---|---|
| `your-username` | Only applies to your user account |
| `ALL=` | On this machine |
| `(root)` | The commands run as root (admin) |
| `NOPASSWD:` | No password needed for the commands that follow |
| `/usr/bin/pmset -a disablesleep 0, ...1` | The **only** two commands this applies to |

So this is **not** "I never need a password". Every other `sudo` command still asks for one,
and even `pmset` with different options still asks. I typed my password once, during setup, to prove I'm allowed to create the rule.

### Why the install command looks the way it does

| Piece | Why |
|---|---|
| `echo "..." > /tmp/wakeful` | Writes the rule to a temporary file first instead of editing system files directly |
| `visudo -cf /tmp/wakeful` | Checks the syntax (`-c` check, `-f` this file). A broken sudoers file can stop `sudo` from working at all, so this check matters |
| `&&` | Only runs the install if the check passed |
| `sudo install -m 440 -o root -g wheel` | Copies the file into place, owned by root and read-only, which is what macOS requires for sudoers files |

### Is it safe?

The worst thing another program could do with this rule is turn lid-closed sleep on or off.
That's annoying but not dangerous. It can't be used to run anything else as admin.

### In the code

```python
subprocess.run(["sudo", "-n", "/usr/bin/pmset", "-a", "disablesleep", "1" if flag else "0"])
```

`sudo -n` means non-interactive. If the rule is missing, it fails immediately instead of hanging forever
waiting for a password. The app then shows an error banner telling me to check this setup.

---

## Running the app

```bash
cd ~/Personal_Projects/wakeful
source .venv/bin/activate
python app.py
```

Closing the window stops the app and **always** restores normal sleep.

---

## Using the app

| Part of the window | What it does |
|---|---|
| **Status light** | Amber means awake (lid closed is OK). Blue means normal sleep is allowed. The line under it says why |
| **Toggle (top right)** | Pause or resume Wakeful without closing it |
| **App chips** | Apps I'm watching. A green dot means it's running right now. `×` removes it |
| **Add dropdown** | Lists apps currently running that I'm not watching yet. Pick one and hit Add |
| **Battery guard slider** | On battery, let the Mac sleep again below this percentage (5% to 80%). Ignored while charging |

Changes are saved instantly to `~/.wakeful.json` and the backend re-checks right away.

---

## Code walkthrough

### `app.py`

| Piece | Job |
|---|---|
| `load_config()` / `save_config()` | Read and write `~/.wakeful.json`. Missing or broken files fall back to defaults |
| `running_apps()` | Runs `ps -axo comm=` and pulls out the first `*.app` folder in each path. Helper processes like `Claude Helper` live inside `Claude.app`, so they count as Claude |
| `battery_status()` | Parses `pmset -g batt` with a regex to get the percentage and whether it's on AC power |
| `sleep_disabled_now()` | Reads the current `SleepDisabled` value from `pmset -g` so the app knows the starting state |
| `set_sleep_disabled(flag)` | Runs the `sudo -n pmset ...` command. Returns `True` if it worked |
| `Monitor` | The background loop. `check_once()` makes the decision, `run()` repeats it, `update_config()` saves changes and wakes the loop early, `shutdown()` restores sleep |
| `Api` | The bridge to JavaScript. Every public method becomes `window.pywebview.api.method_name()` in the front end. `_monitor` starts with an underscore so pywebview doesn't expose it |
| `main()` | Starts the monitor thread, opens the window, and makes sure `shutdown()` runs when the window closes |

**Thread safety:** the monitor thread and the window's API calls run at the same time, so shared data
(`cfg` and `status`) is only touched inside `with self.lock:` to avoid reading half-updated values.

**Only acting on changes:** `pmset` only runs when the decision flips, not every 10 seconds.

### `ui/index.html`

- Waits for the `pywebviewready` event before calling Python. Calling too early would fail because the bridge isn't connected yet.
- `refresh()` calls `get_state()` every 2 seconds, then `render()` redraws the window.
- App names are inserted with `textContent`, never `innerHTML`, so a weird app name can't inject HTML.
- The dropdown and slider skip redrawing while I'm using them, so the 2-second refresh doesn't fight me.

---

## Troubleshooting

| Problem | Fix |
|---|---|
| Red banner: "Couldn't change sleep settings" | The sudoers rule is missing or wrong. Run the test command from Setup step 3, and redo step 2 if it fails |
| `ModuleNotFoundError: No module named 'webview'` | The virtual environment isn't active. Run `source .venv/bin/activate` first |
| An app I want isn't in the dropdown | It has to be running to show up. Open it, wait a couple of seconds, and the list refreshes |
| The Mac still slept with the lid closed | Check that the light was amber. If the battery was below the guard level, it lets the Mac sleep on purpose |
| The app crashed and sleep might still be disabled | Check with `pmset -g \| grep -i sleepdisabled`. If it says `1`, run `sudo pmset -a disablesleep 0` |

---

## Safety notes

- **Before putting the laptop in a bag, close Wakeful** (or pause it). A closed, awake MacBook in a bag can get hot and drain the battery.
- The battery guard is a backup, not a replacement for that habit.
- Closing the window, `Ctrl+C` in Terminal, or a normal quit all restore sleep. A hard crash or `kill -9` can't run cleanup code, so check `SleepDisabled` if that ever happens.

---

## Uninstalling

```bash
sudo rm /etc/sudoers.d/wakeful        # remove the passwordless rule
rm ~/.wakeful.json                    # remove saved settings
rm -rf ~/Personal_Projects/wakeful    # remove the project
sudo pmset -a disablesleep 0          # make sure normal sleep is on
```

---

## Ideas for later

- **Menu bar icon** so it runs without a window open
- **Launch at login** with a `launchd` agent
- **Native Swift version** using SwiftUI and a privileged helper instead of a sudoers rule
- **Schedules**, like "stay awake until 2 a.m. only"
- **Package it as a `.app`** with `py2app` so it opens from the Applications folder
