# Security

TidyHome runs as root on your server, so a weakness in it matters. Please report one privately: **Security → Report a vulnerability** on the page of this repository. Do not open an issue. You will get an answer as soon as I can give one; this is a personal project without a promised time. Only the latest release is fixed.

## What is known and meant

- The figures (load, memory, traffic, disks and their health, the UPS, the time of the last backup, updates and Time Machine under way, apps that do not answer, the number of Jellyfin viewers, how the last night clean-up went and why something was left alone, without the names of apps, images or disks; if Docker refuses to clean its build cache, also the first line of its answer, up to 120 characters) can be read by every user who is signed in to ZimaOS, whatever the role. It is ZimaOS that checks the sign-in, so its weaknesses count here too. Do not expose ZimaOS to the internet. Up to version 1.1 no sign-in was needed.
- For that the service puts a link, `tidyhome-now.json`, into the ZimaOS profile of each user. The profiles lie in `/DATA`, where an app that was given the whole of `/DATA` can write: such an app can show wrong figures. So can every user who is signed in to ZimaOS: its server writes through the link (tried on 1.8.1). While somebody looks, the service writes the right ones over them every 2 seconds, and while nobody does it clears them. The service never reads what lies there.
- The program lies in `/etc/tidyhome`, where only root can write, and not in `/DATA`, where apps can. The service writes to `/run/tidyhome`, the night clean-up to its lock `/run/tidyhome-tidy.lock` and, while Docker cleans the build cache, to a folder `/run/tidyhome-tidy-buildx.*` that is removed right after; the page keeps the layout in the ZimaOS profile of the user and in the browser. The installer also writes `tidyhome.service`, `tidyhome-tidy.service` and `tidyhome-tidy.timer` to `/etc/systemd/system`.
- `/etc/tidyhome/state` is open to root only (mode 700). There the night clean-up keeps the ids of images and the names of files in the network trash with the day it first saw them, and why something was left alone, and the last 10 MB of the logs it emptied. A log can hold secrets of an app: the copies stay until you delete them or uninstall.
- `/etc/tidyhome/settings.conf` belongs to root and only root can write to it (mode 644); every install sets that again. It is read name by name against a fixed list and never run.
- `install.sh` of a release holds the SHA-256 of the archive it downloads.
- On ZimaOS 1.8.1 a question from the server itself (127.0.0.1) is refused without a sign-in too. In the [published code of CasaOS](https://github.com/IceWhaleTech/CasaOS-UserService/blob/main/route/v1.go), which ZimaOS comes from, such a question needs none: on another version look with `curl`.

## What runs as root

The installer, [`install.sh`](install.sh), and two services: the screen, [`src/tidyhome`](src/tidyhome), and the night clean-up, [`src/tidy`](src/tidy) with [`src/tidy-clean.sh`](src/tidy-clean.sh).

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

It deletes. What and when: [README](README.md#the-night-clean-up). It is on after the installation; `sudo /etc/tidyhome/tidyhome tidy off` switches it off.

| What | Why |
|---|---|
| `docker ps`, `docker image ls`, `inspect` of both, `docker system df`, the compose files in `/var/lib/casaos/apps` | what is needed |
| `docker rmi`, `docker builder prune` | old images, old build cache |
| `tail`, `gzip`, `truncate` on the log file of a container | logs over 100 MB |
| `find`, `rm`, `rmdir` in `.trash/smb` on `/DATA` and on the disks in `/media` | old files and empty folders in the network trash |
| `smartctl -n standby`, the list of mounts, `/dev/disk/by-uuid` | does the disk sleep, is it the same one |
| `systemctl` on its own timer and service | on, off |

What guards the deletion:

- **What could not be checked is not deleted.** If Docker does not answer or the clock is not to be trusted, the night deletes nothing. If a step cannot check something, the night ends there. Only a build cache that could not be cleaned does not end it: the logs and the trash after it do not depend on it and are checked by themselves.
- **The age of a file in the trash is counted twice.** The clean-up must have seen it there for `TRASH_DAYS` days, and its ctime must be as old. The other ages are counted once: an image must have been needless for seven days in a row by the clean-up's own notes, build cache is unused for seven days by the dates of Docker, an empty folder is unchanged for an hour by its ctime. A jump of the clock does not count as age, except for that hour.
- **Images** go without `-f`: Docker itself refuses what a container needs by then. Volumes and containers are never named in a command that deletes.
- **Logs**: only a file with the very name Docker gives to a log, and not through a link. The packed copy is read back and written to the disk before the log is emptied.
- **The trash**: everybody in the house may write to it, so nothing is deleted by its path. The clean-up steps into the folder, follows no link, and asks the kernel where it stands before every `rm`. Right before the deletion it looks again whether it is the same disk and whether something is mounted in the trash.
- **Settings** that cannot be read lead to less deletion: `TIDY` that is not `1` is off, `TRASH_DAYS` that is no number is never, a disk or folder in `TRASH_SKIP` that is not there stops the emptying of every trash.

What stays open: if a folder is moved at the very moment of an `rm`, the up to 100 names given to this one may still go from the new place ([how long that is](docs/MEASUREMENTS.md)). And lines an app writes to its log between the copy and the emptying are lost.

**No sandbox of systemd.** `ProtectSystem`, `PrivateTmp` and the like give a service a view of the mounts of its own, and what it mounts there nobody else sees: ZimaOS would go on serving its own page. Tried on systemd 257, not on ZimaOS: with each of `PrivateTmp`, `ProtectSystem`, `ProtectHome`, `ProtectKernelTunables` and `ProtectControlGroups` the bind mount was not there outside the service. Options that leave the mounts alone (`NoNewPrivileges`, `RestrictAddressFamilies`) did not hide it; they are not used yet, because nobody has tried the whole service with them.
