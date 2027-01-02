# Tests

| Test | What it proves | Needs |
|---|---|---|
| `bash tests/figures.test.sh` | the words about disks, arrays, UPS, backup, viewers, on made-up answers; what is asked how often; the text of `check` | Bash 5, GNU tools, `jq`, `sqlite3`: a part without its tool is skipped, and says so |
| `bash tests/tidy.test.sh` | the night service on made-up answers of Docker and systemd: what goes, what stays, when it deletes nothing, what it remembers, its settings, on and off; the order of a night, and which app has its turn; what a person asks for one app; how the disks, the arrays and the Time Machine copies are found to be, on a made-up server, and what is told of it and when; the full check of the disks, the copy of the settings on another disk, what zima-nut says of the battery, and the report, on made-up answers of btrfs, the kernel and the bot; the network trash with the `find` of GNU and of BusyBox. It is in groups that run side by side, as many at once as there are CPUs; `bash tests/tidy.test.sh GROUP…` runs only those (a wrong name prints the list) | Bash 5, `flock`, GNU tools; `jq`, `busybox` and root for one part each: without them it is skipped, and says so |
| `bash tests/awk.test.sh` | every program of awk in `src/` says the same under BusyBox awk, mawk and gawk; an awk, `jq` or `grep` that fails is "not known" to the night, and never a word against an app, its data or an image | Bash 5, `flock`, GNU tools, `jq`; an awk that is not there is skipped, and says so |
| `bash tests/modules.test.sh` | the parts of the night service: how its core calls one, and what happens if that one is not there; what each says of itself in `src/modules`, and that a file of it that is missing, empty, cut off or spoilt is noticed | Bash 5, GNU tools |
| `node tests/ui.mjs` | the screen in a real browser: widgets, alarms, panels, dragging, settings, phone, contrast and size of letters, the way back to the stock page | Node 22+, Chrome |
| `tests/install.test.sh` | the whole life of an install, also over one whose program is damaged or lost; with `TIDYHOME_BEFORE` also the way back to 1.6.0, the release before TidyHome was made of parts: it finds all that the nights have remembered | root on a Linux with systemd **that you can throw away** |
| `tests/update.test.sh` | the bench for the updates of apps: machines in containers, each with the Docker of ZimaOS and a registry of its own, and in it an app with a database whose versions are good, broken in four ways, or good on a copy only; what a power cut leaves; whether the night service tells the good ones from the broken ones; whole nights as systemd starts them, one of them told to stop. A power cut there is a kill of all processes: that something was written without `sync` is not found | root and Docker on a Linux to throw away, the internet |
| `tests/move.test.sh` | on the same bench: the change to a new version in place and the way back with the data, with the plug pulled after every step and once more while the next night puts it right: the app works after that, and its data are all old or all new, to the last byte; what stays untouched when a person has changed the app meanwhile; `docker-compose.yml` in every way it may be written; how long copies are kept | as `update.test.sh` |
| `tests/vm.sh` | the module on a real ZimaOS: the last release, this version over it, a newer one, a restart, `zpkg remove`, the way back to the last release. In between `vm-page.mjs` opens its page in a browser: the widgets for who is signed in, no figures for who is not, and a sign-in that runs out. One night of the clean-up runs there too, with files, a volume, images and a log planted beside what may go: only the large log is cut. On two disks made there, in an array with btrfs, a full check runs, finds what was spoilt on one disk and on both, and is broken off; the settings are copied there and the copy is proved by its sums. After the restart who is not signed in is still refused | root and KVM on a Linux to throw away; the job `vm` on GitHub does it |
| `tests/vm-apps.sh ISO small`, `filled`, `try`, `large`, `cut` | the updates of real apps on a real ZimaOS: Vaultwarden, Jellyfin, Syncthing and Immich of its store, each in an older version and with a little data. `tidy try` for some, a night, the way back, and the plug pulled in the middle of a change. `small` is Vaultwarden, `filled` Jellyfin and Syncthing, in whose files ZimaOS fills in the user and the time zone, `large` Immich, `try` its `tidy try` and the two that must be left alone as the store has them, `cut` the power cut. If ZimaOS could not fetch an image, it is asked up to three times more, and the test says so. In `try` two apps must be left alone, each for the reason that is expected; in `small`, `filled` and `large` the night must update each app, and one that it did not update is a failure, whatever the reason. Lines with `RESULT` say what became of each, those with `ANSWER` what ZimaOS itself shows afterwards. A failure is also an app that does not answer, data of its own that could not be made, data that are gone, a file changed beyond the line of its image, or something left over | as `vm.sh`, and the registries of the apps; the job `apps` of the workflow `vm` does it, all five side by side. Neither a merge nor a release waits for that workflow: look at its result before you set a tag |

`install.test.sh` mounts things and writes to `/etc`. In a virtual machine, never on a server you need:

```bash
sudo bash tests/bench.sh
sudo TIDYHOME_TEST=1 bash tests/install.test.sh
```

For the way back it needs the files of 1.6.0, which git has. Without them that part is skipped, and the test says so:

```bash
git fetch origin tag v1.6.0
mkdir /tmp/before && git archive v1.6.0 | tar -x -C /tmp/before
sudo TIDYHOME_TEST=1 TIDYHOME_BEFORE=/tmp/before bash tests/install.test.sh
```

```bash
sudo TIDYHOME_TEST=1 bash tests/update.test.sh          # all groups at the same time; or name some: answers, bad, choose, copy, cut, dates, fall, good, hands, images, latest, late, needed, night, parts, person, power, spoil, trial, wall, whole
sudo TIDYHOME_TEST=1 bash tests/move.test.sh            # the same; ages, back, begin, file, finish, hand, meanwhile, move, parts, person, proof, tag, together, words
sudo TIDYHOME_TEST=1 bash tests/update/killer.sh 100     # by hand: a hundred updates and ways back, killed at random moments. Half an hour
```

It takes its containers and images away at the end; the build cache of Docker, some hundred megabytes, stays (`docker builder prune` clears it, and that of everybody else); `TIDYHOME_BENCH_KEEP=1` leaves the image of the machine for the next run. What a test can ask of a machine: `tests/update/bench.sh` and `inside.sh`, and for `move.test.sh` also `moves.sh`.

`bench.sh` makes a folder that looks like the web page of ZimaOS, out of `demo/page.html`. The pages of ZimaOS belong to IceWhale and are not in this repository. If you have a server, copy its `/usr/share/casaos/www` and give the folder to `bench.sh` and `ui.mjs` as the argument: then the tests run on the real page.

**What no test here covers:** a real ZimaOS machine with real disks, an array, a UPS and Jellyfin; on a real ZimaOS, that old images, old build cache and old files of the network trash go, for that needs days (`tidy.test.sh` does it with made-up answers and a made-up clock); and a second, ordinary user of ZimaOS with a sign-in and a layout of their own: the open way to make a user (`/v1/users/register`) is there for the first one only, and we know of no documented one for the next. That is tried by hand before a release.
