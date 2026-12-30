# Security

TidyHome runs as root on your server, so a weakness in it matters. Please report one privately: **Security → Report a vulnerability** on the page of this repository. Do not open an issue. You will get an answer as soon as I can give one; this is a personal project without a promised time. Only the latest release is fixed.

## What is known and meant

- The figures (load, memory, traffic, disks and their health, the UPS, the time of the last backup, updates and Time Machine under way, apps that do not answer, the number of Jellyfin viewers) can be read by every user who is signed in to ZimaOS, whatever the role. It is ZimaOS that checks the sign-in, so its weaknesses count here too. Do not expose ZimaOS to the internet. Up to version 1.1 no sign-in was needed.
- For that the service puts a link, `tidyhome-now.json`, into the ZimaOS profile of each user. The profiles lie in `/DATA`, where an app that was given the whole of `/DATA` can write: such an app can show wrong figures. So can every user who is signed in to ZimaOS: its server writes through the link (tried on 1.8.1). While somebody looks, the service writes the right ones over them every 2 seconds, and while nobody does it clears them. The service never reads what lies there.
- The program lies in `/etc/tidyhome`, where only root can write, and not in `/DATA`, where apps can. The service writes to `/run/tidyhome`; the page keeps the layout in the ZimaOS profile of the user and in the browser. The installer also writes `/etc/systemd/system/tidyhome.service`.
- `/etc/tidyhome/settings.conf` belongs to root and only root can write to it (mode 644); every install sets that again. It is read name by name against a fixed list and never run.
- `install.sh` of a release holds the SHA-256 of the archive it downloads.
- On ZimaOS 1.8.1 a question from the server itself (127.0.0.1) is refused without a sign-in too. In the [published code of CasaOS](https://github.com/IceWhaleTech/CasaOS-UserService/blob/main/route/v1.go), which ZimaOS comes from, such a question needs none: on another version look with `curl`.

## What runs as root

All of it is in [`src/tidyhome`](src/tidyhome). While nobody looks at the screen only the first four lines happen.

| What | Why |
|---|---|
| `mount --bind` of one file over `index.html`, `umount` | the page |
| links `tidyhome-now.json` in the ZimaOS profiles | the figures for who is signed in |
| `systemctl`: its own service, on, off and at `uninstall`; the unit of the module, when it brings another version | start and update |
| reading the page of ZimaOS and the list of mounts | is the page still ours |
| `smartctl` on every disk, every half an hour and when a disk is plugged in, not on a sleeping one | health |
| `lsblk`, `stat`, `/sys`, `/proc` | disks, arrays, load, network |
| `/proc/*/fd` of **all** processes: which files are open, not what is in them | is a USB disk free, does a Mac copy |
| `docker ps`, `docker inspect` | apps that do not answer. Who may ask Docker may do everything on a server; it only asks |
| `sqlite3 -readonly` on the database of Jellyfin, without trusting it and not through a link | the number of viewers. `JELLYFIN=0` turns it off |
| `upsc` to NUT on this server, `busctl` to the updater of ZimaOS | UPS, a system update under way |
| the two files of your backup that you name in the settings: the time of both, 16 bytes of one | backup |

**Time limits.** Every program that asks a disk, Docker, the UPS or the updater is ended after 1 to 5 seconds (`smartctl`: 20, and nobody waits for it). A program that hangs inside the kernel, on a dying disk, cannot be ended by anybody: then the figures stop, and the page goes back to the stock look by itself.

**No sandbox of systemd.** `ProtectSystem`, `PrivateTmp` and the like give a service a view of the mounts of its own, and what it mounts there nobody else sees: ZimaOS would go on serving its own page. Tried on systemd 257, not on ZimaOS: with each of `PrivateTmp`, `ProtectSystem`, `ProtectHome`, `ProtectKernelTunables` and `ProtectControlGroups` the bind mount was not there outside the service. Options that leave the mounts alone (`NoNewPrivileges`, `RestrictAddressFamilies`) did not hide it; they are not used yet, because nobody has tried the whole service with them.
