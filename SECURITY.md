# Security

TidyHome runs as root on your server, so a weakness in it matters. Please report one privately: **Security → Report a vulnerability** on the page of this repository. Do not open an issue. You will get an answer as soon as I can give one; this is a personal project without a promised time. Only the latest release is fixed.

## What is known and meant

- The figures (load, memory, traffic, disks and their health, the UPS, the time of the last backup, updates and Time Machine under way, apps that do not answer, the number of Jellyfin viewers) can be read by every user who is signed in to ZimaOS, whatever the role. It is ZimaOS that checks the sign-in, so its weaknesses count here too. Do not expose ZimaOS to the internet. Up to version 1.1 no sign-in was needed.
- For that the service puts a link, `tidyhome-now.json`, into the ZimaOS profile of each user. The profiles lie in `/DATA`, where an app that was given the whole of `/DATA` can write: such an app can show wrong figures. The service never reads what lies there.
- The service runs as root: it mounts one file and reads the health of the disks.
- The program lies in `/etc/tidyhome`, where only root can write, and not in `/DATA`, where apps can. The service writes to `/run/tidyhome`; the page keeps the layout in the ZimaOS profile of the user and in the browser. The installer also writes `/etc/systemd/system/tidyhome.service`.
- To count viewers it reads the database of Jellyfin, read-only and without trusting it. `JELLYFIN=0` turns that off.
- `settings.conf` is read name by name against a fixed list. It is never run.
- `install.sh` of a release holds the SHA-256 of the archive it downloads.
