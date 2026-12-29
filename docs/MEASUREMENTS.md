# How the figures in the README were measured

**The work of the browser** (29 December 2026). The web page of ZimaOS 1.8.1 with the demo server of this repository, headless Chrome on a Mac, a window of 1440 × 900. After 8 seconds of settling, 30 seconds of `TaskDuration` from the DevTools protocol (processor time of the page's main thread). The stock screen is the same page opened with `?native`. The figures of CPU, memory and network change every 2 seconds on both. Both pages ran at the same time in separate browsers.

| Run | Stock screen | TidyHome |
|---|---|---|
| 1 | 476 ms | 131 ms |
| 2 | 523 ms | 130 ms |
| 3 | 538 ms | 158 ms |

Not measured: the work of the graphics chip, other browsers, a phone. The page itself still runs under TidyHome, so the server answers it as before.

**The work of the server** (29 December 2026). Processor time of the service on a ZimaBoard 2 with ZimaOS 1.8.1 and nine containers, from the counter of its systemd unit: 1.17 % of one core with the screen open (45 seconds, the server otherwise quiet), up to 1.7 % during a Time Machine copy, 0.07 % with nobody looking (30 seconds). The process itself takes 5 MB of memory. This is work on top of what ZimaOS does itself.

**The trial on a real server** (the same day). Installed on a ZimaBoard 2 with a RAID 1, a USB disk and a UPS; the figures of the disks, the RAID and the UPS compared with the system's own tools; a widget moved; the server restarted once: the screen, the layout and all the containers came back. After `uninstall` the page of ZimaOS was the same to the byte. Not tried on a ZimaCube, a ZimaBlade or another machine with ZimaOS.
