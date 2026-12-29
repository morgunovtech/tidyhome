# Changelog

## 1.1.0 — 2026-12-29

- TidyHome is also a ZimaOS module: `tidyhome.raw` for `zpkg install`, attached to every release with its checksum. `zpkg remove` gives the stock screen back.
- The heat of older Intel processors (Pentium N, Celeron J), which have a sensor for each core and none for the whole chip: the hottest core is shown.

## 1.0.0 — 2026-12-29

The first public version, for ZimaOS 1.8.1.

- One grid for widgets and apps on the stock home screen of ZimaOS.
- Widgets: CPU, RAM, built-in storage, every disk with its health, UPS, backup with progress, what the server does now, "Safe to restart", "Safe to unplug USB", network, clock with weather.
- Dragging, joined cards, a tray for widgets you do not need, three tile sizes. The layout is kept in the ZimaOS profile.
- An installer that says what it will do, a dry run, `check`, `off`, `uninstall`.
- An unknown page of ZimaOS is left alone.
