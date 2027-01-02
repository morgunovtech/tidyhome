# The guide to TidyHome

Everything in detail: what the night does, what it leaves alone and why, every setting, and how to go back. What TidyHome is for, in two minutes: [README](../README.md).

[Install and update](#install-and-update) · [Remove](#remove) · [Backup, limits](#optional-backup-limits) · [App updates](#app-updates-at-night) · [Clean-up](#the-night-clean-up) · [Health of the disks](#the-health-of-the-disks) · [Only if you ask for it](#only-if-you-ask-for-it) · [Home screen](#the-home-screen) · [Compatibility](#compatibility) · [Privacy](#privacy) · [How it works](#how-it-works) · [What it leaves](#what-it-leaves-outside-this-repository)

## Install and update

**Before you install:** it runs as root, every user of your ZimaOS sees [its figures](#privacy), **at night it [updates your apps](#app-updates-at-night)**, and **every night it deletes** [old Docker images, build cache, large logs and old network trash](#the-night-clean-up), until you switch that off. Not for a server that is open to the internet.

You need ZimaOS and a terminal on it (in its settings: Developer mode → Web-based terminal; or SSH). There are two ways; take one.

**As a ZimaOS module.** One line, nothing to answer, so nobody asks you about the app updates and the night clean-up either: they are on.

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

It says what it found, what it will do, what the night will delete and what it will not touch, then asks. To see all that and change nothing: `sudo bash install.sh --dry-run`.

Either way, reload the page of your server, the first time with Ctrl+Shift+R. The tile **Home screen** holds the settings.

| Command | What it does |
|---|---|
| `sudo /etc/tidyhome/tidyhome check` | is it on, if not why, and what to do next |
| `… tidyhome off` / `… tidyhome on` | the stock screen / TidyHome again; neither changes what happens at night |
| `… tidyhome tidy` | how the last night went, which apps are not updated and why, and when the next night is |
| `… tidyhome tidy health` | how the disks, the arrays and the Time Machine copies are now; `--json` for another program |
| `… tidyhome tidy copy` | a [copy of the settings](#a-copy-of-the-settings-on-another-disk) of the server now, if `SETTINGS_COPY` names a disk for it |
| `… tidyhome tidy report --show` | the [report](#a-report-to-tofsdevops) as it is now; sends nothing |
| `… tidyhome tidy --dry-run` | which apps the night would look at for a new version, which not and why, and what it would delete now; changes nothing |
| `… tidyhome tidy try APP` | tries the new version of an app on a copy of its data; the app is paused for a moment and stays as it is. `try APP IMAGE` tries an image of your choice |
| `… tidyhome tidy back APP` | an app back to the version before its last update, with its data of then; what was written since is set aside. It asks first |
| `… tidyhome tidy off` / `… tidyhome tidy on` | the whole night off / on: the look at the disks, the app updates and the clean-up |
| `… tidyhome figures` | the figures the page gets, as JSON |
| `… tidyhome uninstall` | takes everything away. If `/DATA` is not there it refuses, for an update may be unfinished; `uninstall --data-is-lost` goes on, only for a disk that is lost for good |

To update, do the same again, for the module with `zpkg install --force`. TidyHome does not update itself, only your apps. Your layout and settings stay. If you change from one way to the other, the installer says first who brings the updates from then on (for the module: in `journalctl -u tidyhome-module`).

**To check a download** (from 1.2 on), take `SHA256SUMS` from [the same release](https://github.com/morgunovtech/tidyhome/releases/latest) into the folder of the file:

```bash
sha256sum -c --ignore-missing SHA256SUMS
```

That tells that `tidyhome.raw`, `install.sh` or `tidyhome.tar.gz` came whole. That it was made from this code, on GitHub, is told by `gh attestation verify tidyhome.raw -R morgunovtech/tidyhome`, on a computer with [GitHub's CLI](https://cli.github.com).

## Remove

```bash
sudo /etc/tidyhome/tidyhome uninstall
```

If it came as a module, a second command takes the module away:

```bash
sudo zpkg remove tidyhome
```

The second one alone gives the stock screen back too, within about a minute, but leaves the services, waiting, and their files; the night then deletes nothing. It does not if you ran `install.sh` over the module: then `uninstall` first.

The services, the files, the layouts saved on the server and the packed logs in `/etc/tidyhome/state` go. A night that the timer started is stopped, and `tidy off` stops it too. For one started by hand (`tidy run`) or an installation, `uninstall` waits up to a minute; if that is still at work then, it says so and removes nothing. An update of an app that was cut off is finished first, which may take many minutes; if that does not work, nothing is removed either, and it says what is left and in which folder the data are. If `/DATA` is missing or empty, whether an update was cut off cannot be seen, and nothing is removed: bring that disk back, or restart the server, and run it again. If its data are lost for good, this removes TidyHome all the same: `sudo /etc/tidyhome/tidyhome uninstall --data-is-lost`. While Docker does not answer it goes through too, unless something of an update can be seen: then it asks you to start Docker first. Broken off, it can be given again. Images that were fetched for updates stay in Docker; `sudo docker images` shows them. Copies of the data of apps from before their updates stay in `/DATA/.tidyhome`, if there are any. The page of ZimaOS is then the same to the byte: [a test](../tests/install.test.sh) checks it. What the night has deleted stays deleted. If Docker is gone for good and an app is still marked as paused, move `/DATA/.tidyhome` to another place and run `uninstall` again: then it goes through and says how to wake that app.

**Back to 1.6.0.** Install that version as you have it now. It goes on with all that the nights have remembered, and nothing of this version stays behind.

**Back to 1.5.0 or 1.4.0.** Install that version as you have it now. Two timers stay behind, `tidyhome-verify.timer` and `tidyhome-report.timer`. They start nothing then, and the `uninstall` of the older version does not remove them. This does:

```bash
sudo systemctl disable --now tidyhome-verify.timer tidyhome-report.timer
sudo rm -f /etc/systemd/system/tidyhome-verify.* /etc/systemd/system/tidyhome-report.* /var/lib/systemd/timers/stamp-tidyhome-verify.timer
sudo systemctl daemon-reload
```

**Back to 1.3.2.** It knows nothing of the app updates. So first switch the nights off. That also finishes an update that was cut off; else that app would stay stopped:

```bash
sudo /etc/tidyhome/tidyhome tidy off
```

Go on only if it says that the night service is off and names nothing that is unfinished or cannot be seen. Then install 1.3.2, the module or with the script, as you have it now:

```bash
sudo zpkg install --force https://github.com/morgunovtech/tidyhome/releases/download/v1.3.2/tidyhome.raw
```

```bash
curl -fLO https://github.com/morgunovtech/tidyhome/releases/download/v1.3.2/install.sh
sudo bash install.sh
```

The nights stay off until you want them again: `sudo /etc/tidyhome/tidyhome tidy on`.

1.3.2 leaves `tidyhome-finish.service` behind, which does nothing then, and its `uninstall` does not remove it. This does:

```bash
sudo systemctl disable tidyhome-finish.service
sudo rm -f /etc/systemd/system/tidyhome-finish.service
sudo systemctl daemon-reload
```

The copies in `/DATA/.tidyhome` stay until you delete that folder. Once somebody changes the layout under 1.3.2, it drops from their profile which apps they have left out (`skip`, `unskipped`) and that the word about the updates was read (`toldUpdates`). If you come back to 1.4.0, choose these apps again before the next night, for there is no second day to say no; `UPDATE_SKIP` stays.

**Back to 1.2.0.** Its installer drops `/etc/tidyhome/state`: what the clean-up remembers, and the packed logs. The two units of the night stay behind and do nothing, also after the `uninstall` of 1.2.0. This removes them:

```bash
sudo systemctl disable --now tidyhome-tidy.timer
sudo rm -f /etc/systemd/system/tidyhome-tidy.service /etc/systemd/system/tidyhome-tidy.timer
sudo systemctl daemon-reload
```

## Optional: backup, limits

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

That and the few other settings are in [settings.example.conf](../settings.example.conf). The UPS appears by itself if NUT runs on the server.

## App updates at night

**It changes your apps, and it is on from the day you install it.** To switch it off, put this line into `/etc/tidyhome/settings.conf`. It counts from the next app on, also in a night that is at work:

```
UPDATE=0
```

The [night clean-up](#the-night-clean-up) goes on then. `sudo /etc/tidyhome/tidyhome tidy off` switches off both.

**To leave out single apps**, tick them on the home screen: tile **Home screen** → App updates. What one user ticks counts for all. Or name them in the settings: `UPDATE_SKIP=jellyfin,immich`. The names are those of the folders in `/var/lib/casaos/apps`.

**To go back** to the version before the last update, with the data of then:

```bash
sudo /etc/tidyhome/tidyhome tidy back APP
```

It works for 7 days after an update, and it asks first.

**The first update** comes a day after the first night of 1.4.0 at the earliest, so you have a day to say no. **To see which apps it would look after**, and which not and why, without changing anything: `sudo /etc/tidyhome/tidyhome tidy --dry-run`. It does not ask whether there is a new version.

**What it never does:** update ZimaOS or TidyHome; touch a container that is no app of ZimaOS; change more in a `docker-compose.yml` than the version of the image; update an app whose data it cannot copy.

| What the last night did | Which apps are left alone, and why |
|---|---|
| <img src="images/night.webp" alt="The panel of the widget Tidy: when the last night was, which app it has updated, how much was freed that night and so far, what it does and how to switch it off" width="380"> | <img src="images/updates.webp" alt="App updates in the settings: three apps that are not updated, each with the reason, and a box for every other app to leave it out" width="380"> |

### How a night goes

The updates come first, then the clean-up. The app that was looked at the longest ago is the first. For each app:

1. **Is there a new version?** It asks the registry the image comes from: Docker Hub, `ghcr.io`, `lscr.io` or `quay.io`, without an account.
2. **A copy of the data.** Most of it is copied while the app runs. For the last part the app is paused, so that the copy is of one moment.
3. **The present version is tried on the copy**, to know what a working app answers. Then **the new version, on a fresh copy.** Both run without network to the outside, without ports and without devices. Your app goes on running meanwhile. A version has up to 10 minutes for its first good answer, and up to 30 if only its own health check is still to come.
4. **The change.** The data are copied once more, the new version takes the place of the old one, and it is watched in the same way. At the end of the night it is looked at again.
5. **The way back.** If it does not work, the old version comes back with the data from the copy, and the new one is not tried again for 7 days.

If the old version does not work either, the app is **down**: the widget Tidy is red and names it, ZimaOS shows a notice, and a message goes to `NOTIFY_URL` if you have set one.

Before the first update each night checks the programs that updates lean on. If one is missing or does not do what it must, no app is updated, and the widget Tidy says which one it is. The clean-up goes on only if it can do without that program; it needs most of them itself, and then nothing is deleted that night either. See [the clean-up](#the-night-clean-up).

**The waits**

- Each app is updated once a week at most.
- A big step, such as from 1.9 to 2.0, waits until it has been seen for 7 days. For AdGuard Home from version 1 on, a step such as from 1.1 to 1.2 waits too; one from 0.107 to 0.108 does not. A tag that moves, such as `latest`, waits only if its images say their version.
- It goes through one major version at a time, and first to the newest of the present one.
- A version that was built half a year or more before the one you run is of an older line, and is passed over for good.
- An app that cannot be proved to work on its copy is tried again after 7 days.
- A version you went back from is not offered again, only one after it.
- After four hours the night begins with no other app, and before that with none whose health check comes so late that the night could last longer for it. It goes on the next night.

An image with a full version, such as `1.2.3`, gets a newer one of the same kind. A shorter tag, such as `latest` or `16`, stays as it is, and what it stands for is fetched anew.

**The pause.** In one update an app is paused three times: before each of the two trials and before the change. In our [measurement](MEASUREMENTS.md) one pause was up to 4 seconds. With a slow disk or very many files it is longer; after 2 minutes the copying is given up, the app goes on and is not updated; as a rule it is tried again after 7 days. At the change the app is away for as long as the new version takes to start.

### Where the copies lie, and how much room they take

All of it is in `/DATA/.tidyhome`, which only root can open.

| Folder | What | How long |
|---|---|---|
| `kept/APP` | the data of the app from before its last update | 7 days after a good update; one that did not end well stays |
| `aside/APP/DATE` | what an app wrote after an update, if it went back | 30 days; `sudo /etc/tidyhome/tidyhome tidy` names the folder. With `TIDY=0` or after `tidy off` nothing is cleared away here |
| `try` | the copy for the trial | until the trial is over |

A copy is as large as the data of the app. An update is begun only if there is room for one, for its largest file a second time, and 3 GB to spare; the change is made only if there would be room for a way back too: that is about twice the data of the app. A trial also needs as much free memory as the app uses, and 512 MB more. If something of that is missing, the app stays as it is.

A folder outside `/DATA/AppData` is copied up to 5 GB. A larger one, or one that another app uses too, such as your films, is left out if no database is found in it. The trial sees only its first folders and the small hidden files in them, and **what the new version changes there does not come back**.

### By hand

`… tidy try APP` tries the version a night would take, or an image you name, and changes nothing in the app. It takes up to half an hour or so, and pauses the app for a moment, once or twice.

`… tidy back APP` stops the app and brings back the old version and the old data. What was written since then is set aside and **not merged**: you find it in `/DATA/.tidyhome/aside`. If you have changed its image or its folders by hand since the update, or a disk is not there, it says so and changes nothing. Anything else you have changed in its `docker-compose.yml`, such as a port or a setting, stays as you left it and applies to the old version too. If another app uses the same moving tag by now, such as `latest`, or if that cannot be found out, it says so first: that other app may get the older version the next time it is made anew.

Neither works while a night is at work. A night that a power cut or `tidy off` has cut off in the middle of a change is finished first: after the next start of the server, in the next night, or at once by `sudo /etc/tidyhome/tidyhome tidy finish`. That happens with `UPDATE=0` and `TIDY=0` too, for until then the app may stand still.

### Which apps are left alone

`sudo /etc/tidyhome/tidyhome tidy` names each of them and why. The home screen does too. The most common reasons:

- One that is switched off, or that runs with other settings than its `docker-compose.yml` says.
- One with a `.env` beside its `docker-compose.yml` that sets a name ZimaOS fills in too: `PUID`, `PGID`, `TZ`, `AppID`, `DefaultUserName` or `DefaultPassword`. Which of the two counts cannot be told.
- One whose `docker-compose.yml` names a device that the server does not have. ZimaOS starts such an app without it, but it could not be made anew. The Jellyfin of the ZimaOS store is one on many servers.
- One whose container was renamed by hand.
- One to which a whole disk is open, such as all of `/DATA`, if it may write there.
- One that shares processes, memory or network with another container.
- One that keeps data in a Docker volume or in the container itself, or uses a folder in `/DATA/AppData` together with another app.
- One with a database in a large or shared folder outside `/DATA/AppData`.
- One whose image is from another registry, was built by you, or is fixed by its digest (`@sha256:…`).
- One whose image has a tag that moves, such as `latest`, if another app, even a stopped one, uses the same tag of that image: the other app would get the new version too, untried, when it is made anew. If the `docker-compose.yml` of another app cannot be read, that is not known, and it is left alone too. With a full version, such as `1.2.3`, both are updated.
- One that shows nothing on its copy by which one could tell that it works. That can happen if it needs a device or the internet.
- One whose main part shows nothing but a page on a port by chance, another one at each start.
- One with so many small files that the last part of the copy takes more than 2 minutes.

If the home screen keeps something for a user that cannot be read, no app at all is updated that night: that user may have left one out. The reason stands in the widget Tidy.

### What it cannot see or do

- **A page that opens is not yet an app that works.** It compares the answers of the pages, the health check of the app, and for seven apps something of their own (AdGuard Home, Calibre-Web Automated, Home Assistant, Jellyfin, RomM, Syncthing, Tailscale). So it notices a version that is wholly broken, not one in which a single function is.
- A database called `.jpg`, or by another ending of pictures, films, sounds or books, may be missed. Then it is not copied.
- Settings that an app keeps as plain files in the container itself are not noticed, and are lost with the update.
- What an app writes between the last copy and the change, or after the update, is set aside on a way back and not merged.
- A Redis that belongs to an app and gets no new version keeps running, and what it holds is not taken back.
- If one folder of an app has grown much and a later one has shrunk, the room may run short during the copy. Then the app is not updated, and as a rule is tried again after 7 days.
- After a power cut in the very moment in which an app starts, Docker may hold its port until the server is started again. The reason then says so.
- The label `com.docker.compose.depends_on` of an updated container is empty. TidyHome does not need it; another tool might.
- It was tried on test machines, with made-up apps and, on a ZimaOS in a virtual machine, with four apps of its store (Vaultwarden, Jellyfin, Syncthing, Immich), and on one real server, where so far only the trial on a copy of the data was made, not yet an update.

**Settings**, in `/etc/tidyhome/settings.conf`:

| Setting | What it does |
|---|---|
| `UPDATE=0` | no app is updated |
| `UPDATE_SKIP=jellyfin,immich` | these apps are not updated: the names of their folders, separated by commas |
| `NOTIFY_URL=https://…` | an address that takes a text by POST, such as that of ntfy. It gets the title of an app that is down after an update, and once more when it works again, and [what is wrong with a disk](#the-health-of-the-disks) |

## The night clean-up

**It deletes, and it is on from the day you install it.** Every night it frees the disk of what Docker and the network trash leave behind. This switches it off, and on again, together with the [app updates](#app-updates-at-night):

```bash
sudo /etc/tidyhome/tidyhome tidy off
sudo /etc/tidyhome/tidyhome tidy on
```

An update leaves it off if you switched it off. The home screen works without it, and it works without the home screen.

| What goes | When | What stays |
|---|---|---|
| Docker images that nothing needs | after 7 days in a row in which no container, not even a stopped one, and no app of ZimaOS needed them | images you built yourself and never pushed to a registry; and one former image, see below; and what a [way back](#app-updates-at-night) needs |
| Docker's build cache | unused for 7 days | what was used since |
| The log of a container, if it is over 100 MB (`json-file`, Docker's usual kind) | the same night | its last 10 MB, packed, for you to read: see below |
| Files in the network trash: `.trash/smb` on `/DATA` and on the disks in `/media`, where ZimaOS puts what was deleted over the network | after 30 days in it, by the date of the file system and by what the clean-up has seen itself; and nothing in its first 30 days on your server, nor in the first 30 of a disk that is new to it | everything outside that folder |
| Copies of the data of apps in `/DATA/.tidyhome` | 7 days after a good update, 30 days for what was set aside: see [above](#where-the-copies-lie-and-how-much-room-they-take) | the copy of an update that did not end well |
| Empty folders in the network trash | when they have been empty and unchanged for an hour: they do not wait 30 days themselves, but the first 30 days of the server and of a new disk count for them too, or as many as `TRASH_DAYS` says if that is more | `.trash/smb` itself |

**Never deleted by the clean-up:** containers, volumes, `/DATA/AppData`, your files outside the network trash, the trash of the Files app of ZimaOS, anything on a cloud drive.

What went does not come back, except that Docker downloads an image again when an app needs it.

**A former image stays.** For an update you made yourself: of every repository (the name of an image without its version) that an app or a container uses, one former image stays: the one with the newest build date. That need not be the one you used last. Two apps on different versions of the same image, say `postgres`, have one former image between them.

**See the list first.** This shows what would go now, after the list of the app updates, and changes nothing:

```bash
sudo /etc/tidyhome/tidyhome tidy --dry-run
```

It is there once TidyHome is installed. On the first day it can only name build cache and logs: images need 7 days, the trash 30. It makes no packed copies, so it can name a log that the night then leaves alone. It also makes its list when the clean-up is switched off, though no night will delete anything then.

**When.** Between 04:30 and 05:00 by the clock of the server; if the server was off then, after its next start. The app updates come before it, so it may be hours later until the clean-up is done.

**When in doubt it leaves things alone.** If Docker does not answer, or the clock of the server went back or far ahead, the whole night is left out, the app updates too. If a program of the server that the clean-up needs does not work, nothing is deleted that night, and the widget says which one. After more than 3 days without a night, because the server or the night service was off, the first night deletes and updates nothing either, and the days in between do not count as age. If something cannot be checked on the way, the night stops there, and the widget says at what. Only the build cache is passed over: the logs and the trash are still cleaned. The copies of apps have their turn in any case. If it cannot tell which images your apps need, no image goes. A disk that sleeps or is read-only is left for another night, and the widget does not mention it, unless the disk turned read-only during the clean-up. A disk that sleeps every night at that hour is never cleaned, so choose another hour for it.

**What it did.** The widget **Tidy** says when the last night was, how much was freed so far, and why something was left alone. Freed can be too much: every image counts with its full size, also the layers it shares with images that stay. Empty folders count as nothing. `sudo /etc/tidyhome/tidyhome tidy` says the same in the terminal, and when the next night is. The images and logs by name, and the number of files and of empty folders from each trash, are in `sudo journalctl -u tidyhome-tidy`.

**The end of a log** that was emptied lies in `/etc/tidyhome/state/log-NAME.gz`, `NAME` being the container. Only root can read it:

```bash
sudo gzip -dc /etc/tidyhome/state/log-NAME.gz
```

The next copy of the same container takes its place; otherwise it stays until you delete it or uninstall TidyHome. The log is emptied only after the copy was read back. If that fails, or fewer than 50 MB would stay free there, the log is left as it is. Lines the app writes between the copy and the emptying are lost.

**Settings**, in `/etc/tidyhome/settings.conf` ([the example](../settings.example.conf) explains them):

| Setting | What it does |
|---|---|
| `TIDY=0` | the night does nothing: no clean-up and no app update. Only an update that was cut off is still finished |
| `TIDY_AT=04:30` | when it starts, and up to half an hour later. A change counts after `sudo /etc/tidyhome/tidyhome tidy on`, or after an update |
| `TRASH_DAYS=30` | how long a file stays in the network trash. `0`: for ever, and empty folders stay too. A smaller number does not shorten the first 30 days, a larger one makes them longer, for files and for empty folders |
| `TRASH_SKIP=/media/Archive` | disks whose trash is left alone, separated by commas; a folder stands for its whole disk. If a disk or a folder in it is not there, **no** trash is emptied that night, on any disk, and the widget says so |

A night counts what the file says at that hour, also when you change it meanwhile. If the file is damaged, empty or suddenly gone, that night updates no app and deletes nothing from then on, and says why: what you had left out in it is never touched because of that. To go back to no settings at all, delete the file.

If you take a folder out of the trash at the very moment its files are being deleted, up to 100 files of it may still go. In our [measurement](MEASUREMENTS.md) that moment lasted about a millisecond with small files; with large ones it is longer.

## The health of the disks

The home screen shows it to who looks. So that nobody has to, the night looks too, before anything else, and **tells each fault once: in a notice of ZimaOS, and in a message to `NOTIFY_URL`** if you have set one. When it is over, the notice goes and one more message comes.

![The home screen of a server in trouble: a line at the top names an almost full disk, an array with a disk to replace and a backup that is too old; the same disks are red and orange](images/alarm.webp)

| What | When it is told |
|---|---|
| An array | a disk of it is missing, it did not start, ZimaOS does not have it open, or it is gone. That a spare copy is being made again is no fault by itself |
| A disk | it fails its own test (SMART, or the last self-test that came to its end), has places that cannot be read, has written as much as it was made for, or is hot: 55 °C for a hard disk, 70 °C for an SSD |
| Its room | it is almost full, by the same limits as [on the screen](#optional-backup-limits). One that only fills up is amber there, and no message comes |
| What is on it | it can only be read, as the system makes it after an error; btrfs has counted errors |
| Is it there | it does not answer; a disk inside the server that was there on an earlier night is gone. A USB disk may go |
| Time Machine, in a shared folder of this server | the last finished copy of a Mac is older than 7 days. The first copy may take longer, as long as the Mac writes |
| The battery of the UPS | it runs down much faster than in an earlier power cut. Only with [zima-nut](https://github.com/morgunovtech/zima-nut), which measures it. Without a word from it nothing is claimed, not even that the battery is well |

It is told again only when it gets worse, or when btrfs has counted twice as many errors. ZimaOS 1.8 may show a notice of its own, "Disk damage.", beside it: that one does not say which disk.

**It wakes no sleeping disk** (the [full check](#the-full-check-of-the-disks) and the [copy of the settings](#a-copy-of-the-settings-on-another-disk) do, if you ask for them): of such a one counts what it said last. If a disk with Time Machine copies was written to since it was looked at, and sleeps again, the age of the copies is unknown. What could not be looked at is called unknown, never well. It changes nothing on a disk.

**How it is now**, in words, or as JSON for another program ([what stands in it](HEALTH.md)):

```bash
sudo /etc/tidyhome/tidyhome tidy health
```

```
  ok  Family: the array is whole
  ok  Family: 3.4 TB free
  ok  Family: btrfs has counted no errors
  !   Work, disk sdc: some places on it cannot be read. Plan to replace it
  ok  Air: its last Time Machine copy is less than a day old
  ?   Films, disk sde: it does not tell how it is, or it sleeps and is not woken
```

**It looks once a night**, so a disk that fails in the morning is told of the next night. Who needs it sooner calls that command more often. It is no substitute for a backup: many disks fail without a word before.

`HEALTH=0` in `/etc/tidyhome/settings.conf` switches it off; so does `tidy off`, together with the rest of the night.

## Only if you ask for it

Three things are off until `/etc/tidyhome/settings.conf` asks for them. None of them is on the home screen; `tidyhome tidy` says how they stand.

### The full check of the disks

```
VERIFY=1
```

A disk can lose a file without a word, and it is noticed on the day you open it. The look each night cannot see that, for it reads no files. This check reads everything, at 02:00:

- **on the 8th** btrfs reads all files of each of its disks and compares them with their checksums. What it has a second good copy of it puts right by itself;
- **on the 22nd** each array with a spare copy reads all its disks and compares the copies. Here nothing is put right: of two copies that differ the array cannot tell which is the right one.

It takes hours on a large disk and goes behind everything else the disks have to do. **It wakes the disks it reads.** One disk comes after the other, never two checks at once. An array that is being rebuilt is waited for, for up to half a day. A server that was off at that hour makes up for it at its next start.

What it finds is told like any other fault of a disk. A check that was broken off, by a restart or by you, counts as none: it is called unfinished and comes again on the next of the two days. A fault that an earlier one has found stays until a whole check says otherwise. Until the first one has ended, `tidy health` says that there was none yet. If none has ended for 40 days, that is told too.

To break one off: `sudo systemctl stop tidyhome-verify.service`. ext4, exFAT and NTFS keep no checksums of files: without btrfs and without an array there is nothing to check.

### A copy of the settings on another disk

```
SETTINGS_COPY=/media/RAID
```

If the system disk dies, your files on the other disks are still there, but not what the server was: which apps it had and how they were set up, the users, the shares, the network. Each night, before the updates, this copies it to `/media/RAID/.tidyhome/settings`:

- `casaos`: the folder of ZimaOS with the `docker-compose.yml` of every app and its databases. The databases are copied by SQLite itself, so they are whole also while ZimaOS writes to them;
- `etc`: what was changed in `/etc` on this server, with the settings of TidyHome, but without the file with the passwords of the accounts;
- `system.txt`: the version, disks, arrays, addresses and containers, for you to read;
- `SHA256SUMS`: the sum of each file. `cd` there as root, then `sha256sum -c --quiet SHA256SUMS` says nothing if all is whole.

**There are passwords and keys in it**: in compose files, for connected clouds, for the Wi-Fi. Only root can open the folder, and a disk that keeps no rights of files (exFAT, NTFS, a cloud) is refused. But it is not encrypted: who takes the disk out can read it, and so can who reaches the whole disk over the network as root, as a shared folder of ZimaOS may allow.

The disk has to be another one than that of `/DATA`, and it is woken for this each night. The old copy goes only when the new one is complete. If none could be made, that is told like a fault of a disk, so with `HEALTH=0` no message comes; `tidyhome tidy` says why.

If you name another disk, or take the line out, the copy that was made stays where it is, passwords and all. `tidyhome tidy` and `uninstall` name each such place: delete it yourself when you do not need it any more.

**It is no backup of your data.** The data of apps in `/DATA/AppData` are not in it. And it does not put itself back: it is there for you to take from, file by file. Nobody has yet set up a whole server again from it.

### A report to TofsDevOps

```
REPORT_URL=https://bot.example.com/api/heartbeat/TOKEN/JOB
```

[TofsDevOps](https://github.com/morgunovtech/TofsDevOps) is a Telegram bot that watches sites and servers, for who runs one. Add a job there, take the address it gives you, and each hour the server sends it how the last night went, which app is down, and how the disks, the copies and the battery are.

A server that is down can send no message. The bot notices that no report comes any more, and tells you.

The address is a secret: who knows it can send reports in the name of your server. So close the file: `sudo chmod 600 /etc/tidyhome/settings.conf`. Do not put it into `NOTIFY_URL`. The bot takes a plain message there for "all is well", a message about a broken disk too; TidyHome refuses such an address and says so.

What is sent: `sudo /etc/tidyhome/tidyhome tidy report --show`.

## The home screen

Not another dashboard: a tidier, more telling screen laid over the stock one.

| ZimaOS 1.8.1 | The same server with TidyHome |
|---|---|
| ![The home screen of ZimaOS 1.8.1: a column with the clock, CPU, RAM and one storage card, and large app tiles that run past the window](images/before.webp) | ![The same screen with TidyHome: every disk, the UPS, the backup, the network and all the apps in one grid that fits the window](images/after.webp) |

**More information: the things a NAS is asked about**

- **Every disk, not one figure.** Built-in storage, RAID, internal and USB disks, each with its free space and temperature. The bar shows how full it is, the mark on it from where the screen speaks up.
- **Disks that need you say so.** A failing SMART test, unreadable sectors, a worn SSD, overheating, an array without a disk or being rebuilt.
- **What needs you, in one line above the grid**, the most urgent first. When all is well the line is not there.
- **"Safe to restart" and "Safe to unplug USB".** Before a restart it looks at RAID work, system updates, Time Machine, your backup, an app update under way, files being moved, people watching Jellyfin and the UPS, and says what is in the way. The lamp beside each: steady green is yes, a slow flicker like that of a hard disk at work is not now, an empty one is "could not check". A disk that is missing or failing gives a warning, in steady orange. What could not be checked is named and gives no green light. It does not know about other apps, such as Plex. Files being moved are told from 1 MB/s written, by any program and not only by a copy, or 5 MB/s read; what is slower is not seen, unless it is a backup you [set up](#optional-backup-limits).
- **A click on a widget** tells every fault, what to do about it and all the figures, on a phone and with the keyboard too.
- **Built-in storage has a place of its own.** Apps live there, and it fills up unseen.
- **UPS:** charge, load, and since when the server has been on battery.
- **Backup:** when your last one ended well, red when it is late, the last seven nights, and a ring with the progress while it runs. A night is filled if a copy has ended well since the night before; it is empty if none has, and only an outline if nobody looked, or if the disk with that file was asleep: no disk is woken for it. The night service looks, so the week fills up night by night after the update. With a limit (`BACKUP_HOURS`) above 48 hours there is no week. The panel also says how old the last Time Machine copy is, of several Macs the oldest; without this widget the panel of Tidy does. "Backup 64 %" also makes "Safe to restart" say "Not now".
- **Network:** speed now and in the last ten minutes, traffic since the start, the speed of the link. Like that of the CPU, the line begins when you open the page: the server keeps no history. If you [name an address to ask](#is-there-a-way-out-to-the-internet), it also says "No internet".
- **Tidy:** how the last night went, which apps have a new version since, and how much room it has freed. While the night works, what it is at.
- **Apps that do not answer** are marked on their tile.
- **CPU** with heat and watts, **RAM** with what is free. Weather and the quality of the air beside the clock, if you [choose a city](#weather-and-air).

<a name="weather-and-air"></a>
**Weather and air**

Choose a city in the settings of the home screen. The weather comes from [Open-Meteo](https://open-meteo.com/). The air is the US index (AQI), up to 50 is good; the figure turns orange above 150 and red above 200.

- **Without a key** it is worked out by a model of the European programme Copernicus (CAMS), not measured in your city. So it says "model", and can be far from what a station beside you shows, above all in a city with smog in winter.
- **With a key of [IQAir](https://www.iqair.com/)** it is measured by the stations of your city. Make an account there, ask for a key of the free plan "Community", and put it into the settings of the home screen. It is kept in your ZimaOS profile, and your browser sends it to `api.airvisual.com` and nobody else. If IQAir does not answer, or refuses the key, the figure of the model stands there and says so.

<a name="is-there-a-way-out-to-the-internet"></a>
**Is there a way out to the internet?**

The server knows by itself only whether it is connected to your router. To see also whether the internet behind it is there, name an address in `/etc/tidyhome/settings.conf`:

```
INTERNET_CHECK=https://example.com/
```

While somebody has the home screen open, the server asks it every 2 minutes for the head of its page. Any answer will do. If none comes twice in a row, the widget Network says "No internet". That address sees the one of your server, so take one you trust, such as your own site. Without this line nobody is asked.

**More flexible: your order, not a page builder**

- Drag widgets anywhere in the same grid as the apps.
- Drop one widget on another to join them into one card; pull it out to separate them.
- No dragging needed either: the panel of a widget has Move, Join, Separate and Remove.
- Take away what you do not need: it waits in a tray. Three tile sizes, app names on or off.
- The layout is kept in your ZimaOS profile, so it is the same on every device.
- What your server does not have is never offered: no UPS, no UPS widget.

![Dragging the network widget onto the UPS and backup card joins them](images/drag.webp)

**Less clutter**

- One grid instead of a column and a grid; the apps start a row of their own, so a new disk does not shuffle them. In the pictures above all 14 apps and all the widgets fit a window where the stock screen has to be scrolled.
- Colour means something: orange is for the next days, red is for now, grey is "could not check". A screen where all is well has only small green dots.
- App icons of every shape get one shape.
- Good news is a dot. Words appear when there is something to do, and can be read on any wallpaper.

**Stable: the stock screen is always underneath**

- No file of ZimaOS's own system is changed. (An app update changes the files of that app, see [above](#app-updates-at-night).) If the service of the screen stops, crashes or is removed, the stock screen is back.
- After a ZimaOS update TidyHome first checks that it knows the new page. If it does not, the screen stays off and `check` tells you why. The night service goes on.
- If the figures stop coming, the page returns to the stock look by itself.
- `?native` at the end of the address shows the stock screen at any time.

**Light**

- No container of its own, no database, no open port, nothing to log in to. Two small services, one for the screen and one for the night, and a third that only looks after each start of the server whether an app update was cut off. While a new version is tried at night, a second copy of that app runs for some minutes.
- The one for the screen sleeps when nobody is looking: about 0.07 % of one core, 1.2 % while the screen is open (measured on a ZimaBoard 2).
- A sleeping hard disk is not woken, neither to read its health nor to empty its trash. Only what you have switched on yourself wakes one: `VERIFY` the disks it checks, `SETTINGS_COPY` the one it writes to.

**Fast**

- The browser does less than half the work of the stock screen: 137–167 ms of processor time in 30 seconds against 338–375 ms. While a lamp flickers it is 209–234 ms ([how it was measured](MEASUREMENTS.md)).
- The code and the fonts are part of the page. The only other sites the page ever asks are open-meteo.com, for the weather and the air, and only if you choose a city, and airvisual.com of IQAir, only if you give it a key. What the night service asks is under [Privacy](#privacy).

| Settings | On a phone |
|---|---|
| ![The settings window: names, tile size, the list of widgets](images/settings.webp) | <img src="images/phone.webp" alt="The same screen on a phone, three tiles in a row" width="260"> |

## Compatibility

| ZimaOS | State |
|---|---|
| 1.8.1 | the page this version was made for |
| older, newer 1.x | not tested; it checks the page, and the screen stays off if the page differs |
| 2.0 | announced with a new home screen; expect the screen of TidyHome to stay off until it is adapted |
| CasaOS | not supported |

A weekly job in this repository looks for a new ZimaOS and opens an issue. It works on your device, or does not? [Tell it](https://github.com/morgunovtech/tidyhome/issues/new?template=works.yml): one machine is all it was tried on.

## Privacy

- Nothing is collected and nothing is sent to the author.
- **For the app updates** the server asks the registries of your apps for new versions, at night: `registry-1.docker.io` and `auth.docker.io`, `ghcr.io`, `lscr.io`, `quay.io`. They see the address of your server and which images it asks for, as with every download by Docker. The images are downloaded by Docker, as always. With `UPDATE=0` the night does not ask them; `tidy try` given by hand still does.
- If you set `NOTIFY_URL`, that address gets the title of an app that is down after an update, and once more when it works again; and a sentence about a disk, an array or a Time Machine copy that is not well, with the name of it as the screen shows it, and one when that is over. Nothing else: no serial number, no path, no address.
- If you set `REPORT_URL`, that address gets [the report](#a-report-to-tofsdevops) each hour: the name of the server, and sentences about the last night, the apps that are down after an update or were not updated for a long time, the disks, the arrays, the Time Machine copies, the copy of the settings and the battery, with their names as the screen shows them. No serial number, no address; no path either, but the folder of an app that has no name.
- With `SETTINGS_COPY` the settings of the server, with the passwords in them, lie on one more disk of yours. They go nowhere else.
- **The figures are for who is signed in to ZimaOS**: load, memory, traffic, the names and health of disks, the state of the UPS, the time of the last backup, system updates and Time Machine copies under way, the names of apps that do not answer, the number of Jellyfin viewers; and of the night: when the last one was and how it went (done, off, or not finished and why), how much it has freed and since when, what it is at, when the last Time Machine copy was made, in which of the last seven nights your backup had ended well, and the reasons why images, logs or trash were left alone. Those reasons name no app, image or disk, and no folders but ZimaOS's and TidyHome's own. Of the app updates they do name the apps: which one is being updated, which have a new version since the last night, which is down, which could not be updated for long, which is left alone, and why. Every user of ZimaOS sees them, not only an administrator. Without a sign-in ZimaOS refuses them: [a test](../tests/vm-page.mjs) asks a real one. Up to version 1.1 anyone who could open the address of the server could read them.
- If you choose a city, your browser asks `api.open-meteo.com` for the weather and `air-quality-api.open-meteo.com` for the air, and `geocoding-api.open-meteo.com` while you look for the city. Without a city nobody is asked. If you put in a key of IQAir, your browser asks `api.airvisual.com` for the air instead. They see the address of your browser and where the city lies. The key lies in your ZimaOS profile, where you and an administrator of the server can read it; it is not left in the storage of the browser.
- If you set `INTERNET_CHECK`, the server asks that address every 2 minutes while the home screen is open, for the head of its page alone.

## How it works

The system partition of ZimaOS is read-only. At start the service of the screen makes a copy of the home page in memory, adds one style and one script to it, and lays the copy over the original with a bind mount. The figures lie in one file in memory that only root can read; a link to it in the ZimaOS profile of each user lets ZimaOS itself give them to who is signed in. Stop that service and all of it is gone. It runs as root because mounting and reading disk health need it.

The night is a service of its own, started by a timer of systemd. It looks how the disks are, updates the apps as told [above](#how-a-night-goes), asks Docker what is needed, writes what it has seen to `/etc/tidyhome/state`, and deletes. It runs as root too. The full check of the disks and the report have a timer each, which start nothing until you ask for them.

TidyHome is made of these parts. A later version will let you choose among them; in this one the settings named here switch them off.

| Part | Name | What it does | What to know | Setting | Without that line | Needs |
|---|---|---|---|---|---|---|
| `screen` | Home screen | your server's figures on ZimaOS's own screen | shows | – | – | – |
| `health` | Disk alerts | looks every night, tells you when something is wrong | looks, tells | `HEALTH` | 1 | – |
| `updates` | App updates | a new version at night; the one before comes back if it fails | changes apps | `UPDATE` | 1 | – |
| `docker` | Docker clean-up | images nobody needs any more, old build cache, big logs | deletes | – | – | – |
| `trash` | Network trash | old files in the recycle bins of your shares | deletes your files | `TRASH_DAYS` | 30 | – |
| `verify` | Full disk check | reads every disk twice a month and compares what it finds | reads disks for hours | `VERIFY` | 0 | btrfs or an array, and Disk alerts |
| `report` | Report | tells a monitor outside each hour how the server is | sends out | `REPORT_URL` | – | a job of TofsDevOps |
| `copy` | Copy of the settings | the settings of ZimaOS and of your apps, each night on another disk | writes a copy, has passwords in it | `SETTINGS_COPY` | – | another disk |

So read them before you trust them, Bash files with comments:

- [`src/tidyhome`](../src/tidyhome): the screen
- [`src/tidy`](../src/tidy): the night, and what you ask for by hand
- [`src/tidy-common.sh`](../src/tidy-common.sh): what several parts of the night use
- [`src/tidy-disks.sh`](../src/tidy-disks.sh): how the disks are, and in which words that is said
- [`src/tidy-docker.sh`](../src/tidy-docker.sh): the clean-up in Docker
- [`src/tidy-trash.sh`](../src/tidy-trash.sh): the clean-up of the network trash
- [`src/tidy-health.sh`](../src/tidy-health.sh): what is new about the disks, and who is told
- [`src/tidy-verify.sh`](../src/tidy-verify.sh): the full check of the disks
- [`src/tidy-copy.sh`](../src/tidy-copy.sh): the copy of the settings
- [`src/tidy-report.sh`](../src/tidy-report.sh): the report
- [`src/tidy-tonight.sh`](../src/tidy-tonight.sh): which apps have their turn in a night, and what you ask for one of them
- [`src/tidy-registry.sh`](../src/tidy-registry.sh): which versions there are
- [`src/tidy-apps.sh`](../src/tidy-apps.sh): what an app is made of, and whether it works
- [`src/tidy-choose.sh`](../src/tidy-choose.sh): whether an app gets a new version, and which
- [`src/tidy-update.sh`](../src/tidy-update.sh): the copy and the trial
- [`src/tidy-move.sh`](../src/tidy-move.sh): the change and the way back
- [`src/modules`](../src/modules): what each part of the table is called and which files belong to it

**If a file of TidyHome is missing or damaged**, install TidyHome again. That brings all its files back, keeps your settings and changes nothing of your apps. If `sudo /etc/tidyhome/tidyhome check` answers nothing, or only with an error such as "No such file" or "command not found", it is the program itself that is lost: then no night begins either, and the cure is the same.

Until then it depends on the file:

- **A file of the screen**, such as `home.js`: at most the screen is spoilt or stays away. The night goes on as before.
- **A file of the night**, which are `tidy`, `tidy-*.sh` and their lists in `modules`: no app is updated and nothing is deleted. `check` says so. The night still does what it has the files for: it looks at the disks, copies the settings, finishes an update that was cut off. Without `tidy`, `tidy-common.sh` or `tidy-disks.sh` it does not begin.

With a file of the night lost, these commands are careful too:

- **`tidy try`** tries nothing. **`tidy back`** works if all files of the app updates are there, `modules/updates` too.
- **`uninstall`** removes nothing if it sees an update that was cut off and cannot finish it, or if `tidy-common.sh` or `tidy-disks.sh` is lost; it says what to do. If `tidy` itself is lost, or a file of the app updates and no such update is seen, it goes through and says that it could not tell. Then do not delete `/DATA/.tidyhome`: the newest data of an app may lie only there.

[SECURITY.md](../SECURITY.md) lists what guards the deletion and the updates.

## What it leaves outside this repository

| Where | What |
|---|---|
| Your server | the module `tidyhome`, if you chose it (`zpkg remove` takes it away); `/etc/tidyhome` (in `state` what the night remembers and the packed logs); `/DATA/.tidyhome` with the copies of the data of apps, which `uninstall` leaves there for you to delete; the same for `.tidyhome/settings` on the disk in `SETTINGS_COPY`, if you named one; in `/etc/systemd/system` `tidyhome.service`, `tidyhome-finish.service` and a `.service` and a `.timer` each of `tidyhome-tidy`, `tidyhome-verify` and `tidyhome-report`; `tidyhome.json` and `tidyhome-now.json` in the ZimaOS profile of each user; `uninstall` removes all but the copies. An updated app keeps its new version |
| Each browser | the last layout and city (`gs-screen`, `gs-cards`, `gs-page`), so the page opens without a jump; it goes when you clear the site data of your server |
| Accounts, keys, servers | none |

