# Wakeful prototype (Python)

The first version of Wakeful: a Python app with a small window built with pywebview.
It has been replaced by the native menu bar app in [`../app`](../app) and is kept here for
reference. It uses the same rules and the same settings file (`~/.wakeful.json`), but lacks
the internet recovery added later.

Don't run it at the same time as the menu bar app; both control the same sleep setting.

## Run it

```bash
cd prototype
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python app.py
```

It needs the same permission rule as the app (`make permissions` from the repository root).

[DOCUMENTATION.md](DOCUMENTATION.md) is the original write-up of how this version works.
