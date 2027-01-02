# Taking part

Thank you for looking. TidyHome has one maintainer with little time, so these rules exist to make a yes quick and a no polite.

## What TidyHome is

A ZimaOS server that looks after itself: apps updated with a way back, leftovers cleared, a word when a disk is not well, and the familiar home screen that shows it. It is not a dashboard builder.

| Fits | Does not fit |
|---|---|
| A figure or a warning that an owner of a NAS acts on | Decoration, animations, clocks and calendars of a new kind |
| Something ZimaOS users have asked for (link it) | Widgets for other services, embedded pages, RSS |
| Support for another disk, UPS, array or version of ZimaOS | Themes and icon packs |
| Fewer words, fewer clicks, less work for the server | A new dependency, a container, a build step, tracking |
| A fault made visible, or shown more honestly | Anything that weakens "the stock screen always comes back" |

## The way in

1. **A fault, a typo, a small fix**: send the pull request straight away.
2. **Anything new**: open an issue first and wait for the label `accepted`. A pull request with a new feature and no accepted issue is closed, however good the code is: it is unfair to let you build something that will not be taken.
3. One pull request, one thing. Under about 300 changed lines if you can.
4. A person reads every pull request; an assistant may read it first. There is no promised date. Silence for three weeks is a good reason to write once more.

Not taken into this repository, but you like it? Fork it: the license allows it, and the README will gladly link to a good fork.

## What a change must keep

1. **The stock screen comes back** when the service stops, breaks or is removed, to the byte.
2. **No file of ZimaOS's own system is written**, no port is opened, nothing is sent anywhere but the questions to the registries of the apps, and what the owner has asked for: the message, the report (`NOTIFY_URL`, `REPORT_URL`) and the question whether there is a way out (`INTERNET_CHECK`). An update of an app writes only what belongs to that app.
3. **It costs nothing unseen.** Files of the kernel every 2 seconds, programs every 10 seconds or more seldom, nothing while nobody is looking, but for the one run at night and, if the owner has asked for them, the hourly report and the full check of the disks twice a month. Only that check and the copy of the settings, which the owner has to ask for too, wake a sleeping disk.
4. **What a server does not have is not offered.** What could not be checked is grey, never green.
5. **Colour only when something must be done, and movement only while something is at work.** Two things may move: the ring of the night, and the lamp of "Safe to restart" or "Safe to unplug USB" while the answer is "not now". Both stand still for who has asked the system for less motion.
6. **No dependencies**: Bash and the tools ZimaOS ships, plain JavaScript and CSS.
7. **What could not be checked is not deleted.** What the night deletes stands in docs/GUIDE.md, and a dry run shows it. The clean-up deletes no containers, no volumes, nothing of `/DATA/AppData`. Every new thing that goes needs a test of what must stay beside it.
8. **No app is changed without a way back.** First a whole copy of its data and a trial on it, then the change. What cannot be copied is left alone. A new step needs a test that pulls the plug after it.
9. **Nothing hidden**: no minified code, no downloads at run time but the images of the owner's own apps, no text from the server put into the page as HTML.

A part calls only what is common (src/tidyhome, src/tidy, src/tidy-common.sh, src/tidy-disks.sh) and its own. The core calls a part only with if_there and there_and. A new part is a file in src/modules, and its functions, and its place in the order of the night in src/tidy. What a person or systemd sees of it is named there too: a command in the list at the end and in `usage`, a line of `tidy status` in `tidy_status`, a setting in `by_default` and `tidy_settings`, a timer in `tidy_on` and `tidy_off`. Units of systemd are also named in install.sh and in `uninstall`. Each src/tidy-*.sh ends with the line by which the loader knows that it was read to its end; tests/rules.sh checks that line and the border between the parts.

`src/tidyhome`, `src/tidy`, `src/tidy-*.sh` and `install.sh` run as root on other people's servers. Changes there are read line by line and tried on a real ZimaOS before a release.

## Trying it

```bash
node demo/serve.mjs          # the screen with invented figures: http://127.0.0.1:8377
DEMO=alarm node demo/serve.mjs   # the same server in trouble; also "unknown" and "many"
node tests/ui.mjs            # the screen in a real Chrome
bash tests/figures.test.sh   # the words about disks, UPS, backup
bash tests/tidy.test.sh      # the night service
bash tests/modules.test.sh   # the parts of the night service, and one that is missing
bash tests/registry.test.sh  # which version comes next
bash tests/apps.test.sh      # what an app is made of, and whether it works
bash tests/awk.test.sh       # the programs of awk under BusyBox, mawk and gawk
```

The whole life of an install and the updates of apps need a throw-away Linux: [tests/README.md](tests/README.md). GitHub runs them on every pull request, and red checks are not merged. Two things are apart: the tests on a real ZimaOS in a virtual machine run only if something changes that decides about them (the paths stand in [vm.yml](.github/workflows/vm.yml)), and the hundred updates killed at random moments are started by hand.

Pictures in issues and pull requests: take them from the demo, or look twice for names, addresses and disks of your own.

## Code written with an assistant

Fine, this project was. You answer for it: you have read it, run it and can explain it. A pull request whose author cannot is closed.

By sending a change you agree that it is published under the [MIT license](LICENSE).
