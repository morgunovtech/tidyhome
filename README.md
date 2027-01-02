# TidyHome for ZimaOS

Your ZimaOS server updates its own apps, clears up after them, and tells you when a disk is not well. If an update does not work, the old version comes back with its data. One look at the home screen shows whether anything needs you.

[Install](#install) · [What you get](#what-you-get) · [Before you install](#before-you-install) · [Everyday commands](#everyday-commands) · [Remove](#remove) · [The whole guide](docs/GUIDE.md)

![The home screen of ZimaOS with TidyHome, explained: 1, every disk by its name and how much is free on it; 2, the UPS and the backup with its last seven nights; 3, the night service, which updates apps, looks at the disks and clears up; 4, whether you can restart the server or unplug the USB disk now](docs/images/hero.webp)

*A demo server: everything on the pictures is invented.*

## What you get

| What you did yourself | What TidyHome does |
|---|---|
| Look for new versions of your apps, update them, and hope | Updates them at night. A version that does not work on a copy of your data never reaches your app |
| Notice a missing disk of the RAID weeks later | Looks at your disks each night and tells you: in ZimaOS and, if you like, on your phone |
| Wonder whether the Mac still makes its backups | Tells you when the last Time Machine copy of a Mac on this server is older than 7 days |
| Find a photo that cannot be opened any more, years later | If you ask for it, reads every file on your btrfs disks once a month and compares the copies in your arrays |
| Lose the system disk, and with it how every app was set up | If you ask for it, copies the settings of the server and its apps to another disk each night |
| Find out why the built-in storage is full again | Removes old Docker images, build cache, huge logs and old network trash |
| Open three pages before you restart the server | Says "Safe to restart", or what is in the way |

<a name="app-updates-at-night"></a>
### Your apps stay up to date, and you can go back

Each new version is first tried on a copy of the app's data, while your app goes on running, but for a few short pauses. Only if it works there does it take the place of the old one. If it fails later that night, the old version comes back with the data from before.

You noticed a problem only the next day? For 7 days one command brings back the old version and its data: `sudo /etc/tidyhome/tidyhome tidy back APP`.

Not every app can be updated this way. One whose data cannot be copied safely is left alone, and the home screen says which and why. You can leave out any app yourself with one tick.

![How an app is updated: its data are copied, the new version is tried on the copy; if it works it takes the place of the old one and is watched, if not the app and its data stay as they are; for 7 days one command brings the old version back](docs/images/update.webp)

[How a night goes, and which apps are left alone](docs/GUIDE.md#app-updates-at-night)

<a name="the-health-of-the-disks"></a>
### You are told when a disk needs you

An array without one of its disks, a disk that fails its own test or cannot be read in places, one that is too hot, almost full, read-only or gone, errors counted by btrfs: each is told once, and once more when it is over. Nobody has to look at a screen for it.

It wakes no sleeping disk. What it could not look at it calls unknown, never fine.

![A server in trouble: the home screen names an almost full disk, an array with a disk to replace and a backup that is too old, and messages say the same in whole sentences, for example "Family: a disk of the array is missing, so there is no spare copy now"](docs/images/told.webp)

Three more things begin only when you ask for them in the settings: a [full check of the disks](docs/GUIDE.md#the-full-check-of-the-disks) twice a month, a [copy of the server's settings](docs/GUIDE.md#a-copy-of-the-settings-on-another-disk) on another disk each night, and an [hourly report](docs/GUIDE.md#a-report-to-tofsdevops) to the Telegram bot TofsDevOps, which also notices when the server itself is silent.

[Everything it looks at, and when it tells you](docs/GUIDE.md#the-health-of-the-disks)

<a name="the-night-clean-up"></a>
### The storage does not fill up with leftovers

Docker images nobody has needed for 7 days, old build cache, logs over 100 MB, and files that have lain in the network trash for 30 days go at night. Containers, volumes, the data of your apps and your files outside that trash are never cleaned up. [The exact list](docs/GUIDE.md#the-night-clean-up)

### One look answers the questions you have

| ZimaOS 1.8.1 as it comes | With TidyHome |
|---|---|
| ![The stock home screen: one storage card for all disks, large app tiles that run past the window](docs/images/before.webp) | ![The same server with TidyHome: every disk, the UPS, the backup and all apps in one window](docs/images/after.webp) |

- **Is anything wrong?** One line above the apps says it, the most urgent first. When all is well, the line is not there.
- **How much room is left?** Every disk has its own figure, not one for all.
- **Can I restart it now, or unplug the USB disk?** It looks at RAID work, backups, updates, files being moved and people watching Jellyfin, and says yes or what is in the way.
- **Did my backup run? Is the server on battery?** Both have a widget, if you have them. The one of the backup shows the last seven nights.
- **What has the night done?** Which apps have a new version, and how much room it has freed. While it works, what it is at.

It is the home screen you know, with your apps, your wallpaper and your login. You can move, join and remove the widgets. [More about the screen](docs/GUIDE.md#the-home-screen)

## Before you install

**It is for you if** you run ZimaOS at home, want its apps up to date without watching over them, and would rather be told than have to look.

**It is not for you if** your server is open to the internet, you run CasaOS, or you want to approve each update yourself.

What you should know:

- **App updates and the clean-up are on from the start.** What the clean-up deletes does not come back. The first app update comes a day after the first night at the earliest, so you have a day to say no.
- **It notices an app that is broken, not every fault in it.** An update can go wrong in a way the night does not see. TidyHome does not replace a backup.
- **It runs as root**, and every user of your ZimaOS sees its figures.
- **It was made for ZimaOS 1.8.1 and runs on one real server, a ZimaBoard 2.** On that one no app update has been due yet, only a trial; the updates themselves were tested on a ZimaOS in a virtual machine. If ZimaOS changes its page, the stock screen is shown and the night goes on.

## Install

Open a terminal on the server (ZimaOS settings: Developer mode → Web-based terminal; or SSH).

**In one line**, as a ZimaOS module. It asks nothing:

```bash
sudo zpkg install https://github.com/morgunovtech/tidyhome/releases/latest/download/tidyhome.raw
```

**Or with the script**, which first shows what it will do and then asks:

```bash
curl -fLO https://github.com/morgunovtech/tidyhome/releases/latest/download/install.sh
sudo bash install.sh
```

Then reload the page of your server, the first time with Ctrl+Shift+R. To update TidyHome, do the same again, the module with `zpkg install --force`. [Check a download, and what to do if it does not work](docs/GUIDE.md#install-and-update)

## Everyday commands

All begin with `sudo /etc/tidyhome/tidyhome`. You need none of them for it to work.

| Command | What it does |
|---|---|
| `check` | is all well, if not why, and what to do next |
| `tidy` | how the last night went, and which apps are not updated and why |
| `tidy --dry-run` | what the next night would look at and delete; changes nothing |
| `tidy health` | how the disks and the Time Machine copies are now |
| `tidy copy` | a copy of the server's settings now, if you have named a disk for it |
| `tidy back APP` | an app back to the version before, with its data of then |
| `tidy off` / `tidy on` | the whole night off / on |

<a name="optional-backup-limits"></a>
**Settings** are in `/etc/tidyhome/settings.conf`: `UPDATE=0` switches off only the app updates, `HEALTH=0` only the look at the disks, `NOTIFY_URL=` sends messages to your phone, for example through ntfy. `VERIFY=1` turns the full check of the disks on, `SETTINGS_COPY=/media/DISK` the copy of the settings. [How to show your own backup](docs/GUIDE.md#optional-backup-limits) · [All settings](settings.example.conf)

## Remove

```bash
sudo /etc/tidyhome/tidyhome uninstall
```

If it came as a module, then also `sudo zpkg remove tidyhome`. The stock screen is back, and your apps stay, with the versions they have by then. No file of ZimaOS's own system was changed. [What stays behind, and how to go back to an older version](docs/GUIDE.md#remove)

## Privacy

Nothing is collected and nothing is sent to the author. At night the server asks the registries of your apps for new versions. If you set `NOTIFY_URL` or `REPORT_URL`, that address gets the messages or the report. If you choose a city, your browser asks open-meteo.com for the weather and the air, or iqair.com for the air if you give it a key of yours. If you set `INTERNET_CHECK`, the server asks that address whether it answers. [In detail](docs/GUIDE.md#privacy)

## More

- [The guide](docs/GUIDE.md): everything in detail, also [how it works](docs/GUIDE.md#how-it-works) and [what it leaves on the server](docs/GUIDE.md#what-it-leaves-outside-this-repository)
- [CHANGELOG.md](CHANGELOG.md): what is new · [SECURITY.md](SECURITY.md): what guards your data · [docs/HEALTH.md](docs/HEALTH.md): the health of the disks for other programs
- **It works on your device, or does not?** [Tell it](https://github.com/morgunovtech/tidyhome/issues/new?template=works.yml). Ideas and fixes are welcome too: [CONTRIBUTING.md](CONTRIBUTING.md)

<a name="as-is"></a>
A personal project, shared as it is: no warranty ([MIT](LICENSE), fonts: OFL) and no promise of support.

Built by [Semyon Morgunov](https://s.morgunov.tech) with Claude Code as pair programmer. Unofficial: ZimaOS and ZimaBoard are names of IceWhale Technology, used here only to say what this works with.
