# Changelog

## 1.3.2 — 2026-12-31

**The night clean-up now says more exactly what it did and what it left alone.** What it deletes has not changed.

- If you set other days for the network trash, the first word about the clean-up now names the day from which it really empties the trash. With `TRASH_DAYS=0` it does not promise to empty it at all.
- If some container logs were emptied and others were left alone, the widget no longer says that all of them were left alone.
- A file that somebody takes out of the trash while the old files are being deleted no longer stops the night. If something in the trash could not be looked at or could not be deleted, the widget says which, or both.
- A disk that turned read-only during the clean-up is told as such. Before, it was "not the same disk any more".
- When the clock of the server went back, the reason now says what to do if the clock is right after all. "Freed since" then starts anew.
- If the build cache cannot be cleaned, the journal of the night service now has a line of what Docker answered: `sudo journalctl -u tidyhome-tidy`. The page and `tidyhome check` do not show it, because it may name a folder.
- If the name of an app has a colon, the line of the alarm no longer has two of them.
- A broken letter in the name of an app that did not come back after the night no longer keeps the page from reading the figures. The letter is shown as `?`.
- `tidyhome check | head` ends without an error message.

## 1.3.1 — 2026-12-31

**The night clean-up now gets to its end.** In 1.3.0 it stopped after the old images on real servers with ZimaOS: the build cache, the container logs and the network trash were not cleaned, and the widget said that the night did not come to its end. Nothing wrong was deleted.

- The reason: Docker cleans its build cache with a plugin that wants to write to the home folder of root, and on ZimaOS that is read-only. The plugin now gets a folder of its own in `/run`, which is removed right after.
- If the build cache cannot be cleaned all the same, the logs and the trash still are. The night then does not count as a good one, and says why.
- When a night stops, the widget, `tidyhome check` and the journal name the step: the old images, the build cache, the container logs or the network trash.
- The 30 days of a file in the network trash count from the first night that sees it there. The nights of 1.3.0 did not get that far, so they do not count.
- Our test on a virtual ZimaOS did not notice, because Docker could clean its build cache there. It now makes the home folder of root read-only first.

## 1.3.0 — 2026-12-31

**TidyHome now deletes.** Every night it clears old Docker images, build cache, very large container logs and what has lain long in the network trash. It is on after the update. To switch it off:

```bash
sudo /etc/tidyhome/tidyhome tidy off
```

To see first what would go, without deleting: `sudo /etc/tidyhome/tidyhome tidy --dry-run`.

**What the night deletes**

- Docker images that no container and no app has needed for 7 days in a row. Images you built yourself and never pushed to a registry stay. So does one former image of every repository that an app or a container uses: the one with the newest build date, not always the one you used last.
- Docker's build cache, unused for 7 days.
- Container logs over 100 MB (`json-file`). The last 10 MB are kept, packed: `sudo gzip -dc /etc/tidyhome/state/log-NAME.gz`. Lines written between the copy and the emptying are lost.
- Files that have lain 30 days in the network trash (`.trash/smb`). None in the first 30 days after the installation, nor in the first 30 of a disk that is new to the server. `TRASH_DAYS` changes the number, `0` is never; a smaller one does not shorten the first 30 days, a larger one makes them longer.
- Empty folders in the network trash, once they have been empty and unchanged for an hour. They do not wait 30 days themselves, but none goes in those first days either.
- Never: containers, volumes, `/DATA/AppData`, your files outside the network trash, the trash of the Files app of ZimaOS.
- What it cannot check it leaves alone. A sleeping disk is not woken.
- All of it, with the settings: [The night clean-up](https://github.com/morgunovtech/tidyhome#the-night-clean-up).

**What you see**

- A new widget, Tidy: when the last night was, how much was freed so far, and why something was left alone. A message tells of the clean-up until somebody presses "Got it".
- Every user who is signed in to ZimaOS can see that. The reasons name no app, image or disk, and no folders but ZimaOS's and TidyHome's own.
- The page no longer slides down by itself after a reload when the icons of the apps load slowly.

**For who looks after the server**

- There is a second service, `tidyhome-tidy.timer`. It starts between 04:30 and 05:00. A changed `TIDY_AT` counts after `sudo /etc/tidyhome/tidyhome tidy on` or after an update.
- `tidyhome off` switches off only the screen, `tidyhome tidy off` only the night. `uninstall` takes both away, and the packed logs.
- On a page of ZimaOS that TidyHome does not know, an update now replaces the old version all the same. The screen of ZimaOS stays until TidyHome knows the page; the night works.
- Take a folder out of the network trash at the very moment it is being deleted, and up to 100 of its files may still go: about a millisecond with small files, longer with large ones ([measured](https://github.com/morgunovtech/tidyhome/blob/main/docs/MEASUREMENTS.md)).
- Going back to 1.2.0 drops what the clean-up remembers and the packed logs. The `uninstall` of 1.2.0 leaves two units behind that do nothing. To remove them: `sudo systemctl disable --now tidyhome-tidy.timer; sudo rm -f /etc/systemd/system/tidyhome-tidy.service /etc/systemd/system/tidyhome-tidy.timer; sudo systemctl daemon-reload`.
- With very many files in the network trash the clean-up needs memory: 525 MB for 100,000 with long names. If the server runs out of it, the clean-up is stopped first.
- What runs as root at night and what guards the deletion: [SECURITY.md](https://github.com/morgunovtech/tidyhome/blob/main/SECURITY.md).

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
