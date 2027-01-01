# Security

TidyHome runs as root on your server, so a weakness in it matters. Please report one privately: **Security → Report a vulnerability** on the page of this repository. Do not open an issue. You will get an answer as soon as I can give one; this is a personal project without a promised time. Only the latest release is fixed.

## What is known and meant

- The figures (load, memory, traffic, disks and their health, the UPS, the time of the last backup, updates and Time Machine under way, apps that do not answer, the number of Jellyfin viewers, how the last night went and why images, logs or trash were left alone, without the names of apps, images or disks; and of the app updates, by name, which app is being updated, is down, could not be updated for long or is left alone, and why) can be read by every user who is signed in to ZimaOS, whatever the role. It is ZimaOS that checks the sign-in, so its weaknesses count here too. Do not expose ZimaOS to the internet. Up to version 1.1 no sign-in was needed.
- For that the service puts a link, `tidyhome-now.json`, into the ZimaOS profile of each user. The profiles lie in `/DATA`, where an app that was given the whole of `/DATA` can write: such an app can show wrong figures. So can every user who is signed in to ZimaOS: its server writes through the link (tried on 1.8.1). While somebody looks, the service writes the right ones over them every 2 seconds, and while nobody does it clears them. The service never reads what lies there.
- The program lies in `/etc/tidyhome`, where only root can write, and not in `/DATA`, where apps can. The service writes to `/run/tidyhome`, the night service to its lock `/run/tidyhome-tidy.lock` and, while it works, to a folder `/run/tidyhome-tidy.lock-apps` that only root can open and that is removed at the end (it holds the settings of the apps, passwords among them, in memory and not on a disk; `tidy --dry-run` and the report have one of their own beside it, for as long as they run), and, for the last answers of sleeping disks, to `/run/tidyhome-health`; the page keeps the layout in the ZimaOS profile of the user and in the browser. The full check of the disks has a lock of its own, `/run/tidyhome-verify.lock`. The installer also writes `tidyhome.service`, `tidyhome-finish.service` and a service and a timer each of `tidyhome-tidy`, `tidyhome-verify` and `tidyhome-report` to `/etc/systemd/system`.
- `/etc/tidyhome/state` is open to root only (mode 700). There the night keeps the ids of images and the names of files in the network trash with the day it first saw them, why something was left alone, what became of the updates of each app, and the last 10 MB of the logs it emptied. A log can hold secrets of an app: the copies stay until you delete them or uninstall.
- `/DATA/.tidyhome` holds copies of the data of apps, with all the secrets in them: passwords, databases, private files. It is open to root only (mode 700), but it lies in `/DATA`, and an app that runs as root and was given the whole of `/DATA` can read it, as it can read the data themselves. A copy goes 7 days after a good update, what was set aside after 30. `uninstall` leaves them: delete the folder yourself. If you back up `/DATA`, they are in the backup too.
- **The copy of the settings holds passwords and keys**, and is made only if you name a disk in `SETTINGS_COPY`. It lies in `.tidyhome/settings` there, open to root only (mode 700), and is not encrypted: ZimaOS has no program for that which TidyHome could lean on. So who takes the disk out can read it; so can an app that runs as root and was given that disk, and who may use the whole disk as a shared folder of ZimaOS, for Samba may open it as root there. A disk that keeps no rights of files is refused. The passwords of the accounts of the server (`shadow`) are not in it. Nothing of its contents is printed or sent. `uninstall` leaves it and says where it is, also of one on a disk that was named there before or is not connected now. If you back up that disk, it is in the backup too.
- **An update brings a program of somebody else to your server without asking you.** It comes from the registry and the repository your app uses already, over HTTPS, and Docker checks that it is what the registry says. Nobody checks what is in it. If a publisher is broken into, its next version comes to you by night; a big step waits 7 days, a small one does not. If you do not want that: `UPDATE=0`, or `UPDATE_SKIP` for single apps.
- `/etc/tidyhome/settings.conf` belongs to root and only root can write to it; every install sets that again. Everybody on the server can read it (mode 644), also the addresses in `NOTIFY_URL` and `REPORT_URL`, unless you close it with `chmod 600`; an install leaves it closed. It is read name by name against a fixed list and never run.
- The night asks the registries Docker Hub, `ghcr.io`, `lscr.io` and `quay.io` over HTTPS, without an account or a key. What they answer is taken as the word of a stranger: no other host is asked, whatever they point to, and no redirect is followed. `NOTIFY_URL` gets the title of an app, or the name of a disk, an array or a Mac with what is wrong with it, and nothing else. `REPORT_URL` gets [the hourly report](docs/GUIDE.md#a-report-to-tofsdevops). Both addresses go to `curl` by its standard input, so they are not in the list of processes, and neither is ever printed or written to the journal; `tidyhome tidy` shows the name of the host of `REPORT_URL`.
- `install.sh` of a release holds the SHA-256 of the archive it downloads.
- On ZimaOS 1.8.1 a question from the server itself (127.0.0.1) is refused without a sign-in too. In the [published code of CasaOS](https://github.com/IceWhaleTech/CasaOS-UserService/blob/main/route/v1.go), which ZimaOS comes from, such a question needs none: on another version look with `curl`.

## What runs as root

The installer, [`install.sh`](install.sh), and the services: the screen, [`src/tidyhome`](src/tidyhome); the night, [`src/tidy`](src/tidy) with `src/tidy-*.sh`; and `tidyhome-finish.service`, the same program once after each start of the server, to finish an app update that was cut off.

### The screen

It deletes nothing of yours. While nobody looks at it only the first four lines happen.

| What | Why |
|---|---|
| `mount --bind` of one file over `index.html`, `umount` | the page |
| links `tidyhome-now.json` in the ZimaOS profiles | the figures for who is signed in |
| `systemctl`: its own service, on, off and at `uninstall`; the unit of the module, when it brings another version | start and update |
| reading the page of ZimaOS and the list of mounts | is the page still ours |
| `smartctl` on every disk, every half an hour and when a disk is plugged in, not on a sleeping one | health |
| `lsblk`, `stat`, `/sys`, `/proc` | disks, arrays, load, network |
| `/proc/*/fd` of **all** processes: which files are open, not what is in them | is a USB disk free, does a Mac copy |
| `docker ps`, `docker inspect` | apps that do not answer. Who may ask Docker may do everything on a server; the screen only asks |
| `sqlite3 -readonly` on the database of Jellyfin, without trusting it and not through a link | the number of viewers. `JELLYFIN=0` turns it off |
| `upsc` to NUT on this server, `busctl` to the updater of ZimaOS | UPS, a system update under way |
| the two files of your backup that you name in the settings: the time of both, 16 bytes of one | backup |

**Time limits.** At night a question to Docker is ended after 30 seconds to 10 minutes. For the screen, every program that asks a disk, Docker, the UPS or the updater is ended after 1 to 5 seconds (`smartctl`: 20, and nobody waits for it). A program that hangs inside the kernel, on a dying disk, cannot be ended by anybody: then the figures stop, and the page goes back to the stock look by itself.

### The night clean-up

It deletes. What and when: [the guide](docs/GUIDE.md#the-night-clean-up). It is on after the installation; `sudo /etc/tidyhome/tidyhome tidy off` switches off the whole night, this and the app updates.

| What | Why |
|---|---|
| `docker ps`, `docker image ls`, `inspect` of both, `docker system df`, the compose files in `/var/lib/casaos/apps` | what is needed |
| `docker rmi`, `docker builder prune` | old images, old build cache |
| `tail`, `gzip`, `truncate` on the log file of a container | logs over 100 MB |
| `find`, `rm`, `rmdir` in `.trash/smb` on `/DATA` and on the disks in `/media` | old files and empty folders in the network trash |
| `smartctl -n standby`, the list of mounts, `/dev/disk/by-uuid` | does the disk sleep, is it the same one |
| `systemctl` on its own timer and services | on, off |

What guards the deletion:

- **What could not be checked is not deleted.** If Docker does not answer or the clock is not to be trusted, the night deletes nothing. If a step cannot check something, the night ends there. Only a build cache that could not be cleaned does not end it: the logs and the trash after it do not depend on it and are checked by themselves.
- **The age of a file in the trash is counted twice.** The clean-up must have seen it there for `TRASH_DAYS` days, and its ctime must be as old. The other ages are counted once: an image must have been needless for seven days in a row by the clean-up's own notes, build cache is unused for seven days by the dates of Docker, an empty folder is unchanged for an hour by its ctime. A jump of the clock does not count as age, except for that hour.
- **Images** go without `-f`: Docker itself refuses what a container needs by then. The clean-up never names a volume or a container in a command that deletes.
- **Logs**: only a file with the very name Docker gives to a log, and not through a link. The packed copy is read back and written to the disk before the log is emptied.
- **The trash**: everybody in the house may write to it, so nothing is deleted by its path. The clean-up steps into the folder, follows no link, and asks the kernel where it stands before every `rm`. Right before the deletion it looks again whether it is the same disk and whether something is mounted in the trash.
- **Settings** that cannot be read lead to less deletion: `TIDY` that is not `1` is off, `TRASH_DAYS` that is no number is never, a disk or folder in `TRASH_SKIP` that is not there stops the emptying of every trash.

What stays open: if a folder is moved at the very moment of an `rm`, the up to 100 names given to this one may still go from the new place ([how long that is](docs/MEASUREMENTS.md)). And lines an app writes to its log between the copy and the emptying are lost.

### What you have to ask for

Off until `settings.conf` says so. What each of them does: [the guide](docs/GUIDE.md#only-if-you-ask-for-it).

| What | Why |
|---|---|
| `btrfs scrub start`, `cancel` (`VERIFY=1`) | reads all files of a disk. btrfs itself repairs what it has a second good copy of; nothing else is changed |
| `check` and `idle` into `sync_action` of an array (`VERIFY=1`) | compares its copies. Never `repair` |
| `rsync`, `sqlite3 -readonly`, `sha256sum`, `rm` in `.tidyhome` of the disk in `SETTINGS_COPY` | the copy of the settings, and taking the one before away |
| `curl` to `REPORT_URL` | the hourly report |

Without being asked the night runs one program that is not its own: if [zima-nut](https://github.com/morgunovtech/zima-nut) is installed, its `upssched-cmd.sh battery`, which says whether the battery of the UPS ages. Only if that file and every folder above it belong to root and nobody else can write there.

### The app updates

They change your apps. How, and what they cannot see: [the guide](docs/GUIDE.md#app-updates-at-night). They are on after the installation; `UPDATE=0` in `/etc/tidyhome/settings.conf` switches them off.

| What | Why |
|---|---|
| `curl` to the registries; `docker pull` | is there a new version, and the image itself |
| `docker inspect` of containers, images, volumes and networks; reading the folders of an app | what it is made of, where its data lie |
| `docker pause`, `docker unpause`; `rsync` to `/DATA/.tidyhome` | a copy of one moment |
| `docker compose` with a project of its own, `tidyhome-try`; `iptables`, `ip6tables` for its network | the trial on the copy |
| `curl` to the pages of the app on this server, `docker exec` and `docker logs` for the apps with a check of their own | does it work |
| writing `docker-compose.yml` of the app and the notes ZimaOS keeps beside it in `.zimaapp`; `docker compose up`; `docker stop`, `start`, `update`, `tag` | the change and the way back |
| `docker rm` of the containers of the trial, and of those that were made in a change and have never run; `docker rmi` of images that were fetched and are not wanted | tidying up after itself |
| `rm` in `/DATA/.tidyhome` | copies that are old |
| questions to ZimaOS at `127.0.0.1` | a notice about an app that is down; ZimaOS is to look anew which versions run |

What guards them:

- **No copy, no change.** The last part of the copy is made while the app is paused, what may have changed is compared by its content, and the copy is on the disk before the app is touched. What could not be copied or measured, or does not look as its `docker-compose.yml` says, is left alone.
- **The trial is locked in.** Its network has no way out, and rules of the firewall keep it from this server and from other containers. It gets no ports, no devices, no privileges and no sockets of the app, and it works on the copy only. If the rules cannot be set, there is no trial.
- **Every step is written down before it is done.** After a power cut the next start of the server, or the next night, brings the app to one whole state, the old or the new. [A test](tests/move.test.sh) pulls the plug after each step.
- **The way back throws nothing away.** What an app wrote after the update is set aside for 30 days.
- **The folder of the copies** is looked at before every write and every delete: a folder of root alone, on its own disk, no link on the way.
- **Volumes** are never deleted, and a container that has ever run goes only when Compose puts the other version in its place.

**No sandbox of systemd.** `ProtectSystem`, `PrivateTmp` and the like give a service a view of the mounts of its own, and what it mounts there nobody else sees: ZimaOS would go on serving its own page. Tried on systemd 257, not on ZimaOS: with each of `PrivateTmp`, `ProtectSystem`, `ProtectHome`, `ProtectKernelTunables` and `ProtectControlGroups` the bind mount was not there outside the service. Options that leave the mounts alone (`NoNewPrivileges`, `RestrictAddressFamilies`) did not hide it; they are not used yet, because nobody has tried the whole service with them.
