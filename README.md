# Wakeful

Keep your Mac awake, even with the lid closed, only while apps you choose are running.
When none of them are running, or the battery drops below your limit, normal sleep comes back.

## How it works

- `app.py` runs a background loop that checks running apps (`ps`) and battery (`pmset -g batt`).
- It turns lid-closed sleep on or off with `pmset -a disablesleep 1/0`.
- `ui/index.html` is the front end, shown in a native window by pywebview. JavaScript talks to
  Python through `window.pywebview.api`.
- Settings are saved in `~/.wakeful.json`.
- Closing the window always restores normal sleep.

## Setup

```bash
cd ~/Personal_Projects/wakeful
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

### Allow the app to change sleep settings without a password

`pmset` needs admin rights. This rule lets your user run exactly two commands
(`pmset -a disablesleep 0` and `... 1`) without a password, and nothing else.

```bash
echo "$USER ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1" > /tmp/wakeful
visudo -cf /tmp/wakeful && sudo install -m 440 -o root -g wheel /tmp/wakeful /etc/sudoers.d/wakeful
```

To remove it later: `sudo rm /etc/sudoers.d/wakeful`

## Run

```bash
cd ~/Personal_Projects/wakeful
source .venv/bin/activate
python app.py
```

## Check the current state anytime

```bash
pmset -g | grep -i sleepdisabled
```

`SleepDisabled 1` means lid-closed sleep is off. If the app ever crashes and leaves it on:
`sudo pmset -a disablesleep 0`
