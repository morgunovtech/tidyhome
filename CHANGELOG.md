# Changelog

## 1.2.0 — 2026-12-30

The screen says what is wrong at once, and does not call wrong what is not.

- What must be done stands in one line above the grid, the red first, also for a widget you took off the screen. When all is well there is no line and no coloured ring.
- "Restart" has its answer beside it and the reasons under it. Its panel tells what was looked at, on a phone too.
- A ring has the colour of the worst that is known of a disk. Before, a failing disk with free space had a green ring.
- A click on a widget opens its panel: every fault with what to do, all the figures, and Move, Separate, Remove without dragging. It works on a phone and with the keyboard. The System card and the Storage window of ZimaOS open from there, so they are one click further.
- A disk with more than 200 GB free is one step calmer: 82 % with 700 GB left is not amber, 92 % is amber and not red. The limit is `FULL_FREE` in the settings.
- The apps have rows of their own under the widgets, so another disk no longer moves them to other columns. If you put a widget among the apps, the grid is as before.
- Words can be read on any wallpaper and are never smaller than 12 pixels. The date beside the weather is right in every language of ZimaOS we know of.
- Names of disks come whole; a long one is cut in the middle.
- "Usual layout" is "Reset layout", and can be undone.

The figures are no longer open to everybody on the network.

- They are given only to who is signed in to ZimaOS. ZimaOS itself checks that: they lie in the profile of each user, where the layout lies too. Before, anyone who could open the address of the server could read them.
- A page that lies open is loaded again when the sign-in of ZimaOS runs out, every three hours: that is how ZimaOS renews it. Not under an open window.
- A tab that was open during the update shows the stock screen until it is reloaded.
- The files of a release are signed by GitHub: `gh attestation verify tidyhome.raw -R morgunovtech/tidyhome` tells that they were made from this code.
- The test on a virtual ZimaOS now also covers the update from the last release, the way back to it, and the screen after the sign-in has run out.

## 1.1.1 — 2026-12-30

The word about a restart was green in cases where it should not have been.

- Files being written to a plain disk (no RAID, no USB) were not seen at all. Now every disk that holds data counts.
- A backup under way, by the progress it writes, is a reason not to restart. One that went silent halfway is told as stuck, on its own widget too.
- An array without a disk and a failing disk give a warning: "Take care".
- Time Machine and arrays: "could not be read" is no longer taken for "nothing is running".
- "Safe to restart" is now "Restart", with every reason in words, also when it is the UPS. The tooltip says what was looked at. Nothing promises "safe" about apps it does not know.
- A disk keeps its name in any script: one named in Cyrillic was shown as "Disk". One with a digit after a space, "Backup 1", was shown as "Backup" with "No answer".
- README and installer say before the first command that the figures can be read without signing in, and that a module is removed with two commands.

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
