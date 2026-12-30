# TidyHome for ZimaOS

The ZimaOS home screen you already know, showing what you actually need to know about a NAS: disks, backup, power, network, and whether anything speaks against a restart.

[Install](#install) · [What it adds](#what-it-adds) · [Remove](#remove) · [As is](#as-is) · MIT (fonts: OFL)

| ZimaOS 1.8.1 | The same server with TidyHome |
|---|---|
| ![The home screen of ZimaOS 1.8.1: a column with the clock, CPU, RAM and one storage card, and large app tiles that run past the window](docs/images/before.webp) | ![The same screen with TidyHome: every disk, the UPS, the backup, the network and all the apps in one grid that fits the window](docs/images/after.webp) |

*Same window, same apps, same figures: a demo server, everything on it is invented. The pictures are of version 1.2.0.*

TidyHome is not another dashboard. The address, the login, the apps, the wallpaper and the settings are the ones you have. It lays a tidier, more telling screen over the stock one, and [it comes off again](#remove) without a trace on ZimaOS. It is unofficial and not made by IceWhale.

## What it adds

**More information: the things a NAS is asked about**

- **Every disk, not one figure.** Built-in storage, RAID, internal and USB disks, each with its free space and temperature.
- **Disks that need you say so.** A failing SMART test, unreadable sectors, a worn SSD, overheating, an array without a disk or being rebuilt.
- **What needs you, in one line above the grid**, the most urgent first. When all is well the line is not there.
- **"Safe to restart" and "Safe to unplug USB".** Before a restart it looks at RAID work, system updates, Time Machine, your backup, files being moved, people watching Jellyfin and the UPS, and says what is in the way. A disk that is missing or failing gives a warning. What could not be checked is named and gives no green light. It does not know about other apps, such as Plex. Files being moved are told from 1 MB/s written, by any program and not only by a copy, or 5 MB/s read; what is slower is not seen, unless it is a backup you [set up](#optional-backup-limits).
- **A click on a widget** tells every fault, what to do about it and all the figures, on a phone and with the keyboard too.
- **Built-in storage has a place of its own.** Apps live there, and it fills up unseen.
- **UPS:** charge, load, and since when the server has been on battery.
- **Backup:** when your last one ended well, red when it is late, and a ring with the progress while it runs. "Backup 64 %" also makes "Safe to restart" say "Not now".
- **Network:** speed now, traffic since the start, the speed of the link.
- **Apps that do not answer** are marked on their tile.
- **CPU** with heat and watts, **RAM** with what is free. Weather beside the clock, if you choose a city.

**More flexible: your order, not a page builder**

- Drag widgets anywhere in the same grid as the apps.
- Drop one widget on another to join them into one card; pull it out to separate them.
- No dragging needed either: the panel of a widget has Move, Join, Separate and Remove.
- Take away what you do not need: it waits in a tray. Three tile sizes, app names on or off.
- The layout is kept in your ZimaOS profile, so it is the same on every device.
- What your server does not have is never offered: no UPS, no UPS widget.

![Dragging the network widget onto the UPS and backup card joins them](docs/images/drag.webp)

**Less clutter**

- One grid instead of a column and a grid; the apps start a row of their own, so a new disk does not shuffle them. In the picture above all 14 apps and all the widgets fit a window where the stock screen has to be scrolled.
- Colour means something: orange is for the next days, red is for now, grey is "could not check". A screen where all is well has only small green dots.
- App icons of every shape get one shape.
- Good news is a dot. Words appear when there is something to do, and can be read on any wallpaper.

**Stable: the stock screen is always underneath**

- No file of ZimaOS is changed. If the service stops, crashes or is removed, the stock screen is back.
- After a ZimaOS update TidyHome first checks that it knows the new page. If it does not, it stays off and tells you why.
- If the figures stop coming, the page returns to the stock look by itself.
- `?native` at the end of the address shows the stock screen at any time.

**Light**

- No container, no database, no open port, nothing to log in to. One small service.
- It sleeps when nobody is looking at the screen: about 0.07 % of one core, 1.2 % while the screen is open (measured on a ZimaBoard 2).
- A sleeping hard disk is not woken to read its health.

**Fast**

- The browser does less than a third of the work of the stock screen: 130–160 ms of processor time in 30 seconds against 480–540 ms ([how it was measured](docs/MEASUREMENTS.md)).
- The code and the fonts are part of the page. The only other site ever asked is open-meteo.com, for the weather, and only if you choose a city.

| Settings | On a phone |
|---|---|
| ![The settings window: names, tile size, the list of widgets](docs/images/settings.webp) | <img src="docs/images/phone.webp" alt="The same screen on a phone, three tiles in a row" width="260"> |

## Install

**Before you install:** it runs as root, and every user of your ZimaOS sees [its figures](#privacy). Not for a server that is open to the internet.

You need ZimaOS and a terminal on it (in its settings: Developer mode → Web-based terminal; or SSH). There are two ways; take one.

**As a ZimaOS module.** One line, nothing to answer:

```bash
sudo zpkg install https://github.com/morgunovtech/tidyhome/releases/latest/download/tidyhome.raw
```

If `zpkg` says `status code: 404`, the server has only just started: try again in half a minute.

**With the script**, which first tells you everything:

```bash
curl -fLO https://github.com/morgunovtech/tidyhome/releases/latest/download/install.sh
less install.sh
sudo bash install.sh
```

It says what it found, what it will do and what it will not touch, then asks. To see all that and change nothing: `sudo bash install.sh --dry-run`.

Either way, reload the page of your server, the first time with Ctrl+Shift+R. The tile **Home screen** holds the settings.

| Command | What it does |
|---|---|
| `sudo /etc/tidyhome/tidyhome check` | is it on, if not why, and what to do next |
| `… tidyhome off` / `… tidyhome on` | the stock screen / TidyHome again |
| `… tidyhome figures` | the figures the page gets, as JSON |
| `… tidyhome uninstall` | takes everything away |

To update, do the same again, for the module with `zpkg install --force`. Nothing updates by itself. Your layout and settings stay. If you change from one way to the other, the installer says first who brings the updates from then on (for the module: in `journalctl -u tidyhome-module`).

**To check a download** (from 1.2 on), take `SHA256SUMS` from [the same release](https://github.com/morgunovtech/tidyhome/releases/latest) into the folder of the file:

```bash
sha256sum -c --ignore-missing SHA256SUMS
```

That tells that `tidyhome.raw`, `install.sh` or `tidyhome.tar.gz` came whole. That it was made from this code, on GitHub, is told by `gh attestation verify tidyhome.raw -R morgunovtech/tidyhome`, on a computer with [GitHub's CLI](https://cli.github.com).

### Remove

```bash
sudo /etc/tidyhome/tidyhome uninstall
```

If it came as a module, a second command takes the module away:

```bash
sudo zpkg remove tidyhome
```

The second one alone gives the stock screen back too, within about a minute, but leaves the service, waiting, and its files. It does not if you ran `install.sh` over the module: then `uninstall` first.

The service, the files and the layouts saved on the server go. The page of ZimaOS is then the same to the byte: [a test](tests/install.test.sh) checks it.

### Optional: backup, limits

ZimaOS does not know about a backup you made yourself. Give TidyHome a file that your script touches when it ends well, and, if it can, one where it writes its progress: then a copy under way is a reason not to restart, and one that went silent halfway or ended without success is told.

<details><summary>A whole example</summary>

`/etc/tidyhome/settings.conf`, then `sudo /etc/tidyhome/tidyhome on`:

```
BACKUP_STAMP=/DATA/backup/ok
BACKUP_PROGRESS=/run/backup.progress
```

The script, run as root. The folder `/DATA/backup` must be there, and the two folders of `rsync` are yours to change:

```bash
#!/bin/bash
set -eo pipefail
ok=/DATA/backup/ok progress=/run/backup.progress   # BACKUP_STAMP and BACKUP_PROGRESS in settings.conf
trap '[ $? = 0 ] || echo failed >"$progress"' EXIT  # broke off: told within a minute
echo 0 >"$progress"
rsync -a --info=progress2 /media/RAID/Photos/ /media/Backup/Photos/ |
  while read -rd $'\r' _ percent _; do echo "${percent/100%/99%}" >"$progress"; done
touch "$ok"                                         # only here: all of it is copied
echo 100 >"$progress"
```

Touch the stamp only after success: it is what "ended well" means here. A copy whose progress file nobody touches for 10 minutes is called stuck: if yours compares files for longer than that before it copies, let it `touch` the file meanwhile. Tried on Debian with rsync 3.5, a good run and one that broke off; not on ZimaOS itself.

</details>

That and the few other settings are in [settings.example.conf](settings.example.conf). The UPS appears by itself if NUT runs on the server.

## Compatibility

| ZimaOS | State |
|---|---|
| 1.8.1 | the page this version was made for |
| older, newer 1.x | not tested; it checks the page and stays off if the page differs |
| 2.0 | announced with a new home screen; expect TidyHome to stay off until it is adapted |
| CasaOS | not supported |

A weekly job in this repository looks for a new ZimaOS and opens an issue. It works on your device, or does not? [Tell it](https://github.com/morgunovtech/tidyhome/issues/new?template=works.yml): one machine is all it was tried on.

## Privacy

- Nothing is collected and nothing is sent to the author.
- **The figures are for who is signed in to ZimaOS**: load, memory, traffic, the names and health of disks, the state of the UPS, the time of the last backup, system updates and Time Machine copies under way, the names of apps that do not answer, the number of Jellyfin viewers. Every user of ZimaOS sees them, not only an administrator. Without a sign-in ZimaOS refuses them: [a test](tests/vm-page.mjs) asks a real one. Up to version 1.1 anyone who could open the address of the server could read them.
- If you choose a city, your browser asks open-meteo.com for the weather. Without a city nobody is asked.

## How it works

The system partition of ZimaOS is read-only. At start the service makes a copy of the home page in memory, adds one style and one script to it, and lays the copy over the original with a bind mount. The figures lie in one file in memory that only root can read; a link to it in the ZimaOS profile of each user lets ZimaOS itself give them to who is signed in. Stop the service and all of it is gone. The service runs as root because mounting and reading disk health need it, so read [`src/tidyhome`](src/tidyhome) before you trust it: it is one Bash file with comments.

## As is

A personal project, made for one ZimaBoard 2 and shared because others look for the same things. No warranty (see [LICENSE](LICENSE)), no promise of support or of an answer by some date. An update of ZimaOS may switch it off until somebody adapts it. Disk health is what the disk itself reports: it is no replacement for a backup.

## Take part

Fork it, change it, send it back. Bugs and figures a NAS owner misses are the most welcome. Before you write a feature, open an issue: [CONTRIBUTING.md](CONTRIBUTING.md) says what fits and how a change gets in.

## What it leaves outside this repository

| Where | What |
|---|---|
| Your server | the module `tidyhome`, if you chose it (`zpkg remove` takes it away); `/etc/tidyhome`, `/etc/systemd/system/tidyhome.service`, `tidyhome.json` and `tidyhome-now.json` in the ZimaOS profile of each user; `uninstall` removes these |
| Each browser | the last layout and city (`gs-screen`, `gs-cards`, `gs-page`), so the page opens without a jump; it goes when you clear the site data of your server |
| Accounts, keys, servers | none |

---

Built by [Semyon Morgunov](https://s.morgunov.tech) with Claude Code as pair programmer. ZimaOS and ZimaBoard are names of IceWhale Technology, used here only to say what this works with.
