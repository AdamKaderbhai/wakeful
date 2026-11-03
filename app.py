"""
Wakeful: keep your Mac awake (even with the lid closed) only while apps you choose are running.

Backend: a background thread checks every few seconds which apps are running,
then turns lid-closed sleep on or off with `pmset disablesleep`.
Frontend: ui/index.html, shown in a native window by pywebview.
"""

import json
import re
import subprocess
import threading
from pathlib import Path

import webview

CONFIG_PATH = Path.home() / ".wakeful.json"
UI_PATH = Path(__file__).parent / "ui" / "index.html"
DEFAULTS = {"apps": ["Claude"], "enabled": True, "min_battery": 20, "interval": 10}


# ---------- config ----------

def load_config():
    cfg = dict(DEFAULTS)
    try:
        cfg.update(json.loads(CONFIG_PATH.read_text()))
    except (FileNotFoundError, json.JSONDecodeError):
        pass
    return cfg


def save_config(cfg):
    CONFIG_PATH.write_text(json.dumps(cfg, indent=2))


# ---------- system checks ----------

def running_apps():
    """Names of running .app bundles, e.g. {'Claude', 'Docker', 'Safari'}.

    `ps -axo comm=` prints each process's executable path, like
    /Applications/Claude.app/Contents/MacOS/Claude. We take the first
    "*.app" folder in the path, so helper processes nested inside an app
    (Claude Helper, etc.) count as the app itself.
    """
    out = subprocess.run(["ps", "-axo", "comm="], capture_output=True, text=True).stdout
    names = set()
    for line in out.splitlines():
        for part in line.strip().split("/"):
            if part.endswith(".app"):
                names.add(part[:-4])
                break
    return names


def battery_status():
    """Returns (percent, on_ac). percent is None on Macs without a battery."""
    out = subprocess.run(["pmset", "-g", "batt"], capture_output=True, text=True).stdout
    match = re.search(r"(\d+)%", out)
    percent = int(match.group(1)) if match else None
    return percent, "AC Power" in out


def sleep_disabled_now():
    out = subprocess.run(["pmset", "-g"], capture_output=True, text=True).stdout
    match = re.search(r"SleepDisabled\s+(\d)", out)
    return bool(match and match.group(1) == "1")


def set_sleep_disabled(flag):
    """Flip lid-closed sleep. Needs the sudoers rule from the README.

    `sudo -n` means non-interactive: it fails right away instead of
    waiting for a password the app has no way to type.
    """
    result = subprocess.run(
        ["sudo", "-n", "/usr/bin/pmset", "-a", "disablesleep", "1" if flag else "0"],
        capture_output=True,
        text=True,
    )
    return result.returncode == 0


# ---------- monitor ----------

class Monitor:
    def __init__(self):
        self.lock = threading.Lock()
        self.cfg = load_config()
        self.blocking = sleep_disabled_now()
        self.status = {}
        self.wake = threading.Event()  # set it to re-check right away
        self.stopped = False

    def check_once(self):
        with self.lock:
            cfg = dict(self.cfg, apps=list(self.cfg["apps"]))

        running = running_apps()
        active = [app for app in cfg["apps"] if app in running]
        percent, on_ac = battery_status()
        battery_ok = on_ac or percent is None or percent >= cfg["min_battery"]

        if not cfg["enabled"]:
            want, reason = False, "Paused"
        elif not active:
            want, reason = False, "None of your apps are running"
        elif not battery_ok:
            want, reason = False, f"Battery below {cfg['min_battery']}%, letting it sleep"
        else:
            want, reason = True, "Kept awake for " + ", ".join(active)

        error = None
        if want != self.blocking:
            if set_sleep_disabled(want):
                self.blocking = want
            else:
                error = "Couldn't change sleep settings. Did you add the sudoers rule? See the README."

        with self.lock:
            self.status = {
                "awake": self.blocking,
                "reason": reason,
                "battery": percent,
                "on_ac": on_ac,
                "error": error,
                "running": sorted(running, key=str.lower),
            }

    def run(self):
        while not self.stopped:
            self.check_once()
            self.wake.wait(self.cfg["interval"])
            self.wake.clear()

    def update_config(self, **changes):
        with self.lock:
            self.cfg.update(changes)
            save_config(self.cfg)
        self.wake.set()

    def shutdown(self):
        """Always give sleep back when the app closes."""
        if self.stopped:
            return
        self.stopped = True
        self.wake.set()
        if self.blocking:
            set_sleep_disabled(False)
            self.blocking = False


# ---------- API the frontend calls (window.pywebview.api.*) ----------

class Api:
    def __init__(self, monitor):
        self._monitor = monitor  # leading underscore keeps it hidden from JS

    def get_state(self):
        m = self._monitor
        with m.lock:
            return {**m.status, "config": dict(m.cfg, apps=list(m.cfg["apps"]))}

    def add_app(self, name):
        name = str(name).strip()
        apps = self._monitor.cfg["apps"]
        if name and name not in apps:
            self._monitor.update_config(apps=apps + [name])
        return self.get_state()

    def remove_app(self, name):
        apps = [a for a in self._monitor.cfg["apps"] if a != name]
        self._monitor.update_config(apps=apps)
        return self.get_state()

    def set_enabled(self, enabled):
        self._monitor.update_config(enabled=bool(enabled))
        return self.get_state()

    def set_min_battery(self, value):
        self._monitor.update_config(min_battery=max(5, min(80, int(value))))
        return self.get_state()


def main():
    monitor = Monitor()
    threading.Thread(target=monitor.run, daemon=True).start()

    window = webview.create_window(
        "Wakeful",
        str(UI_PATH),
        js_api=Api(monitor),
        width=420,
        height=660,
        resizable=False,
    )
    window.events.closed += monitor.shutdown
    try:
        webview.start()
    finally:
        monitor.shutdown()


if __name__ == "__main__":
    main()
