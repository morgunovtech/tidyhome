# Changelog

## 1.2.0 — 2026-12-30

The screen says what is wrong at once, and does not call wrong what is not. The figures are no longer open to everybody on the network.

**What you see**

- What must be done stands in one line above the grid, the red first, also for a widget you took off the screen. When all is well there is no line and no coloured ring.
- A click on a widget opens its panel: every fault with what to do, all the figures, and Move, Join, Separate, Remove without dragging. It works on a phone and with the keyboard. The System card and the Storage window of ZimaOS open from there, so they are one click further.
- A ring has the colour of the worst that is known of a disk. Before, a failing disk with free space had a green ring.
- A disk with more than 200 GB free is one step calmer: 82 % with 700 GB left is not amber, 92 % is amber and not red. The limit is `FULL_FREE` in the settings.
- The apps have rows of their own under the widgets, so another disk no longer moves them to other columns. If you put a widget among the apps, the grid is as before.
- Words can be read on any wallpaper and are never smaller than 12 pixels. The date beside the weather is right in every language of ZimaOS we know of.
- Names of disks come whole and in any script; a long one is cut in the middle. One named in Cyrillic was shown as "Disk", "Backup 1" as "Backup" with "No answer".
- The tile of the settings is called "Home screen". "Usual layout" is "Reset layout", and can be undone.

**The word about a restart** was green in cases where it should not have been.

- "Safe to restart" has its answer beside it, "Yes", "Take care", "Not now" or "Not checked", and every reason in words. Its panel says what was looked at, and that other apps are not asked.
- Files being written to a plain disk (no RAID, no USB) were not seen at all. Now every disk that holds data counts, from 1 MB/s written or 5 MB/s read.
- A backup under way, by the progress it writes, is a reason not to restart. One that went silent halfway, or ended without success, is told.
- An array without a disk and a failing disk give a warning: "Take care".
- "Could not be read" is no longer taken for "nothing is running" (Time Machine, arrays, Jellyfin, UPS), and an array with a disk that does not tell its health is not called sound. Nor is an array that did not start, or an eMMC that does not tell its wear.
- Jellyfin is known by any name of its image, also when it was started without a compose file.
- A UPS whose battery is still low when the mains are back no longer calls for a shutdown, and one that does not tell its charge is not called empty.
- Ages are counted by the clock of the server: a wrong clock of your computer makes no backup late. And when the clock of the server itself is set back, the figures go on.

**Who can read the figures**

- Only who is signed in to ZimaOS. ZimaOS itself checks that: they lie in the profile of each user, where the layout lies too. Before, anyone who could open the address of the server could read them.
- A page that lies open is loaded again when the sign-in of ZimaOS runs out, every three hours: that is how ZimaOS renews it. Not under an open window.
- A tab that was open during the update shows the stock screen until it is reloaded.

**For who looks after the server**

- `tidyhome check` says why, how fresh the figures are, who can read them and what to do next, without a name in it.
- A USB disk just plugged in is there within 10 seconds, and is asked for its health at once.
- A disk, Docker or a UPS that does not answer cannot hold the rest for more than a few seconds each.
- The files of a release are signed by GitHub, and their sums are in `SHA256SUMS`. How to check both: README.
- What runs as root and why: [SECURITY.md](https://github.com/morgunovtech/tidyhome/blob/main/SECURITY.md).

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
