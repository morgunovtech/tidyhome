# How the figures in the README were measured

**The work of the browser** (29 December 2026). The web page of ZimaOS 1.8.1 with the demo server of this repository, headless Chrome on a Mac, a window of 1440 × 900. After 8 seconds of settling, 30 seconds of `TaskDuration` from the DevTools protocol (processor time of the page's main thread). The stock screen is the same page opened with `?native`. The figures of CPU, memory and network change every 2 seconds on both. Both pages ran at the same time in separate browsers.

| Run | Stock screen | TidyHome |
|---|---|---|
| 1 | 476 ms | 131 ms |
| 2 | 523 ms | 130 ms |
| 3 | 538 ms | 158 ms |

Not measured: the work of the graphics chip, other browsers, a phone. The page itself still runs under TidyHome, so the server answers it as before.

**The same for 1.2.0** (30 December 2026). Only a comparison with 1.1.0, on the stand-in page of `demo/`, headless Chromium on Linux, a window of 1440 × 900, 25 seconds after 8 of settling, all four at the same time: 73 and 100 ms with 1.1.0, 83 and 94 ms with 1.2.0. No difference that this can show. The table above was not measured again on the real page.

**Contrast** (`node tests/ui.mjs` counts it anew every time). The least contrast of a word with its card on a white wallpaper is 4.5 to 1 or more; in 1.1.0 it was 2.3 to 1. Cards of ZimaOS itself, the clock and the names of the apps are not in it.

**The work of the server** (29 December 2026). Processor time of the service on a ZimaBoard 2 with ZimaOS 1.8.1 and nine containers, from the counter of its systemd unit: 1.17 % of one core with the screen open (45 seconds, the server otherwise quiet), up to 1.7 % during a Time Machine copy, 0.07 % with nobody looking (30 seconds). The process itself takes 5 MB of memory. This is work on top of what ZimaOS does itself.

These are figures of 1.1.0; on the ZimaBoard 1.2.0 was not measured. What is new in it while the screen is open: Jellyfin's viewers are asked every 10 seconds and not every minute, 6 ms of processor time each on a made-up database of 20 000 lines (a Linux container on a Mac, 30 December 2026); in return `lsblk`, 3 ms there, is started only when another disk is mounted.

**The trial on a real server** (the same day). Installed on a ZimaBoard 2 with a RAID 1, a USB disk and a UPS; the figures of the disks, the RAID and the UPS compared with the system's own tools; a widget moved; the server restarted once: the screen, the layout and all the containers came back. After `uninstall` the page of ZimaOS was the same to the byte. Not tried on a ZimaCube, a ZimaBlade or another machine with ZimaOS.
