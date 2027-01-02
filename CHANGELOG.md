# Changelog

## 1.8.0 — 2027-01-02

**Each figure of the home screen now has a scale of its own.** Until now everything was a ring.

- **Disks and RAM:** what is free in large figures, and a bar. The mark on the bar of a disk shows from where on the screen speaks up.
- **CPU and Network:** the figure of now, and a line of the last ten minutes. It begins when you open the page.
- **UPS** is a battery. **Backup** shows the last seven nights; they fill up one by one after the update.
- **Safe to restart, Safe to unplug:** a lamp for each. Steady green is yes, a slow flicker is not now, steady orange is "take care", an empty one is "could not check". It does not flicker if your system asks for less motion.
- A ring is left where something runs to its end: a copy, a rebuild.

**More in them**

- **Weather:** larger, with the name of the city and the quality of the air. Without a key that is the figure of a model and says so; with a free key of IQAir it is measured by the stations of your city. [More](https://github.com/morgunovtech/tidyhome/blob/main/docs/GUIDE.md#weather-and-air)
- **Tidy** says what it is at while it works, and in the morning which apps have a new version and how much room it has freed. It has a new icon.
- **Backup** tells in its panel how old the last Time Machine copy of your Macs is. Without that widget the panel of Tidy does.
- **"No internet"** on the widget Network, if you name an address to ask: `INTERNET_CHECK=` in `/etc/tidyhome/settings.conf`. Off until you do. [More](https://github.com/morgunovtech/tidyhome/blob/main/docs/GUIDE.md#is-there-a-way-out-to-the-internet)

**New addresses:** if you have chosen a city, your browser now also asks `air-quality-api.open-meteo.com`, and `api.airvisual.com` if you put in a key.

## 1.7.0 — 2027-01-03

Nothing changes for you in this version. Inside, TidyHome is now made of parts that do not lean on each other, so that a later version can let you choose the ones you want.

- If a file of the night service is missing, empty or damaged, the night says so and updates and deletes nothing. `tidyhome check` says it too. [More](https://github.com/morgunovtech/tidyhome/blob/main/docs/GUIDE.md#how-it-works)
- Installing again is the cure, and now works even if the program `tidyhome` itself is damaged or lost. Your settings stay.
- The installation writes the new files out to the disk before they take the place of the old ones, so that a power cut right after it leaves no empty ones.

## 1.6.0 — 2027-01-02

**Three new things, each off until you ask for it in `/etc/tidyhome/settings.conf`.** Without that the update changes nothing in how your nights go.

- **`VERIFY=1`: a full check of the disks, twice a month.** On the 8th btrfs reads every file and compares it with its checksum, on the 22nd an array compares its copies. It finds a file that has gone bad without a word. It takes hours, goes behind everything else, and wakes the disks it reads. [More](https://github.com/morgunovtech/tidyhome/blob/main/docs/GUIDE.md#the-full-check-of-the-disks)
- **`SETTINGS_COPY=/media/DISK`: the settings of the server on another disk, each night.** The compose files of all apps, the databases and users of ZimaOS, what was changed in `/etc`. For the day the system disk is gone. There are passwords in it: only root can open it, and it is not encrypted. The disk is woken for it. It is no backup of your data. [More](https://github.com/morgunovtech/tidyhome/blob/main/docs/GUIDE.md#a-copy-of-the-settings-on-another-disk)
- **`REPORT_URL=`: an hourly report to the Telegram bot [TofsDevOps](https://github.com/morgunovtech/TofsDevOps)**, if you run it. It also tells you when the server itself is silent. [More](https://github.com/morgunovtech/tidyhome/blob/main/docs/GUIDE.md#a-report-to-tofsdevops)

And one without asking: if [zima-nut](https://github.com/morgunovtech/zima-nut) looks after your UPS, TidyHome passes on when its battery runs down much faster than it did.

The home screen is as it was.

**Also**

- The address of a TofsDevOps job in `NOTIFY_URL` is refused: the bot would have taken a message about a broken disk for "all is well".
- `tidy health --json` has four new kinds: `scrub`, `check`, `copy` and `ups`. It calls the built-in disk "The built-in disk" and no longer "The built-in disk disk mmcblk0".
- The panel of the widget Tidy says that the night looks at the disks too.
- Two timers are new in `/etc/systemd/system`, `tidyhome-verify.timer` and `tidyhome-report.timer`. They start nothing until you ask for it. An older version put over this one leaves them behind: [how to remove them](https://github.com/morgunovtech/tidyhome/blob/main/docs/GUIDE.md#remove).

## 1.5.0 — 2027-01-01

**TidyHome now tells you when a disk is not well, without anybody looking at the screen.** Each night it looks at the arrays, the disks, their room, btrfs and the Time Machine copies of your Macs. This is on after the update.

- **What it tells:** a disk of an array is missing, a disk fails its own test or has places that cannot be read, a disk is almost full or can only be read, btrfs has counted errors, a disk inside the server is gone, the last Time Machine copy of a Mac is older than 7 days. [The whole list](https://github.com/morgunovtech/tidyhome#the-health-of-the-disks).
- **How:** in a notice of ZimaOS, and in a message to `NOTIFY_URL` if you have set one. Once, and once more when it is over.
- **At any time:** `sudo /etc/tidyhome/tidyhome tidy health`, with `--json` [for another program](https://github.com/morgunovtech/tidyhome/blob/main/docs/HEALTH.md).
- **To switch it off:** the line `HEALTH=0` in `/etc/tidyhome/settings.conf`.
- It wakes no sleeping disk and changes nothing on any.

Also on the home screen: a disk whose last self-test failed is called failing, though its SMART status still says that all is well.

**Updates of apps**

- To leave an app alone, or to switch the updates off, counts now also while the app is being copied for its update.
- An app that runs on after an update that was cut off, but does not work any more, is told as down, and not as "not finished".
- An update does not go on if another part of the app, such as its database, got another image after the trial.
- With the home screen open in two windows, the later of two choices about an app counts, and a choice that was lost is no longer drawn as saved.
- `tidy --dry-run` promises no updates when the night service is off.
- Clearer words when Docker does not answer, when the `docker-compose.yml` of an app cannot be read, and when you have changed an app in the middle of its update.

## 1.4.0 — 2027-01-01

**TidyHome now updates your apps by itself.** At night it looks for new versions, and this is on after the update. The first app is updated a day after the first night of 1.4.0 at the earliest.

- **What it does:** it copies the data of the app, tries the new version on that copy, and only then changes the app. If the app does not work with the new version, the old one comes back with its data.
- **What it never does:** update ZimaOS or TidyHome itself, or change an app whose data it cannot copy.
- **To switch it off:** the line `UPDATE=0` in `/etc/tidyhome/settings.conf`. For single apps: `UPDATE_SKIP=jellyfin,immich` there, or the home screen: tile Home screen → App updates. The clean-up goes on.
- **To go back**, within 7 days after an update: `sudo /etc/tidyhome/tidyhome tidy back APP`.

It notices a version that is wholly broken. It does not notice one in which a single function is: a page that opens is not yet an app that works. All of it, with what it cannot see: [App updates at night](https://github.com/morgunovtech/tidyhome#app-updates-at-night).

**How it goes**

- Each app is updated once a week at most. A big step, such as from 1.9 to 2.0, waits until it has been seen for 7 days.
- The present version is tried on the copy first, then the new one. Neither has a network to the outside. The app runs on meanwhile.
- For the copies the app is paused three times: up to 4 seconds each in our [measurement](https://github.com/morgunovtech/tidyhome/blob/main/docs/MEASUREMENTS.md), longer on a slow disk, and never copied for more than 2 minutes in one pause.
- The copy stays in `/DATA/.tidyhome` for 7 days. An update needs free room for about twice the data of the app, and 3 GB.
- After a way back, what the app wrote since the copy is not in it any more. It is set aside in `/DATA/.tidyhome/aside` for 30 days and not merged.
- A version that did not work is tried again after 7 days at the earliest. One you went back from is not offered again.
- Many apps are left alone: among them those with data in a Docker volume or in the container itself, those that may write to the whole of `/DATA`, those that share a network with another container, those whose image has a tag that moves, such as `latest`, which another app uses too, and those with an image from another registry than Docker Hub, `ghcr.io`, `lscr.io` or `quay.io`. The home screen and `sudo /etc/tidyhome/tidyhome tidy` name each of them and why.

**What you see**

- The widget Tidy says which app is being updated, which one could not be updated for long, and, in red, which one is down after an update. An app that is down also gets a notice of ZimaOS.
- The settings have a list of the apps, to leave out single ones, with the reason why an app is not updated.
- "Safe to restart" says "Not now" while an app is being updated, is paused for a copy or goes back to its version before, also when the clock of the server is set right meanwhile. After a night that did not end well, or two days without one, it says that the app updates are not checked.
- Every user who is signed in to ZimaOS can see this, with the names of the apps.
- Before the first updates a message says that they are coming.

**For who looks after the server**

- `tidy --dry-run` shows which apps a night would look after and which not. `tidy try APP` tries a new version on a copy and changes nothing.
- `NOTIFY_URL` in the settings: an address, such as that of ntfy, that gets a message when an app is down after an update, and once more when it works again.
- At night the server now asks the registries of your apps for new versions. With `UPDATE=0` it does not.
- `TIDY=0` and `tidy off` switch off both, the updates and the clean-up. An update that was cut off is finished all the same.
- The night may last for hours now: after four it begins with no other app. The clean-up comes after the updates.
- If a program that updates lean on is missing or does not do what it must, for example after an update of ZimaOS, no app is updated that night, and the widget names the program.
- A new service, `tidyhome-finish.service`, finishes after each start of the server what a power cut has broken off.
- `uninstall` leaves the copies in `/DATA/.tidyhome`. Delete that folder yourself when you do not need it any more.
- Going back to 1.3.2: first `sudo /etc/tidyhome/tidyhome tidy off`, and go on only when it says "The night service is off." and names no update that is unfinished or cannot be seen, or an app whose update was cut off stays stopped. 1.3.2 leaves the new service behind, which does nothing then, and forgets which apps were left out on the home screen. How to remove it: [Remove](https://github.com/morgunovtech/tidyhome#remove).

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
