# How the figures in the README were measured

**The work of the browser** (29 December 2026). The web page of ZimaOS 1.8.1 with the demo server of this repository, headless Chrome on a Mac, a window of 1440 × 900. After 8 seconds of settling, 30 seconds of `TaskDuration` from the DevTools protocol (processor time of the page's main thread). The stock screen is the same page opened with `?native`. The figures of CPU, memory and network change every 2 seconds on both. Both pages ran at the same time in separate browsers.

| Run | Stock screen | TidyHome |
|---|---|---|
| 1 | 476 ms | 131 ms |
| 2 | 523 ms | 130 ms |
| 3 | 538 ms | 158 ms |

Not measured: the work of the graphics chip, other browsers, a phone. The page itself still runs under TidyHome, so the server answers it as before.

**The same for 1.2.0** (30 December 2026). Only a comparison with 1.1.0, on the stand-in page of `demo/`, headless Chromium on Linux, a window of 1440 × 900, 25 seconds after 8 of settling, all four at the same time: 73 and 100 ms with 1.1.0, 83 and 94 ms with 1.2.0. No difference that this can show. The table above was not measured again on the real page.

**The same for 1.8.0** (2 January 2027). The real page of ZimaOS 1.8.1 again, measured as in the table above, but with four browsers at the same time. The last column is 1.8.0 on battery while it copies: a lamp flickers then.

| Run | Stock screen | 1.7.0 | 1.8.0 | 1.8.0, a lamp flickers |
|---|---|---|---|---|
| 1 | 375 ms | 149 ms | 137 ms | 221 ms |
| 2 | 365 ms | 175 ms | 154 ms | 209 ms |
| 3 | 338 ms | 139 ms | 167 ms | 234 ms |

The new scales cost nothing that this can show. The stock screen took less than in December, and why is not known: so the guide says "less than half", no longer "less than a third".

**Contrast** (`node tests/ui.mjs` counts it anew every time). The least contrast of a word with its card on a white wallpaper is 4.5 to 1 or more; in 1.1.0 it was 2.3 to 1. Cards of ZimaOS itself, the clock and the names of the apps are not in it.

**The work of the server** (29 December 2026). Processor time of the service on a ZimaBoard 2 with ZimaOS 1.8.1 and nine containers, from the counter of its systemd unit: 1.17 % of one core with the screen open (45 seconds, the server otherwise quiet), up to 1.7 % during a Time Machine copy, 0.07 % with nobody looking (30 seconds). The process itself takes 5 MB of memory. This is work on top of what ZimaOS does itself.

These are figures of 1.1.0; on the ZimaBoard 1.2.0 was not measured. What is new in it while the screen is open: Jellyfin's viewers are asked every 10 seconds and not every minute, 6 ms of processor time each on a made-up database of 20 000 lines (a Linux container on a Mac, 30 December 2026); in return `lsblk`, 3 ms there, is started only when another disk is mounted.

**The trial on a real server** (the same day). Installed on a ZimaBoard 2 with a RAID 1, a USB disk and a UPS; the figures of the disks, the RAID and the UPS compared with the system's own tools; a widget moved; the server restarted once: the screen, the layout and all the containers came back. After `uninstall` the page of ZimaOS was the same to the byte. Not tried on a ZimaCube, a ZimaBlade or another machine with ZimaOS.

**The date of a move to the network trash** (30 December 2026). The night clean-up of 1.3.0 counts the days a file has been in the trash. Samba keeps the date of the content, so only the ctime can tell the day of the move. Files with a content of 2 January 2020 were deleted today over the network, through the recycle bin of Samba 4.19.5 on Ubuntu (Linux 6.8, a virtual machine, disks made of files), two on each file system. Then the disk was unmounted, the memory of the system emptied, and the disk mounted again.

| File system | ctime after the move | ctime after mounting again |
|---|---|---|
| ext4 | the second of the move | the second of the move |
| btrfs | the second of the move | the second of the move |
| xfs | the second of the move | the second of the move |
| exFAT | the second of the move | 2 January 2020 |
| FAT | 2 January 2020 | 2 January 2020 |

So on exFAT and FAT a file moved today can look years old. That is why the clean-up, on every file system, also waits until it has seen the file itself for as many days. Not measured: NTFS, the Samba of ZimaOS itself, a real USB disk pulled out and plugged in.

**What `find` does at the border of a disk** (the same day). With `-xdev -delete` BusyBox 1.36.1 deleted files on another disk mounted inside the folder; with `-xdev -print` it did not show them. The `find` of ZimaOS is BusyBox too, so the clean-up does not use `-delete`: it asks the list of mounts, leaves such a trash alone, and checks the number of the disk in every folder before it deletes there.

**A file that cannot be deleted** (the same day, a file made immutable with `chattr +i`). `find -delete` of BusyBox 1.36.1 writes the error and still returns 0; GNU find returns 1. So the clean-up does not go by that answer: it looks whether the file is gone, and counts only what is.

**How long an app is paused for the copy of its data** (December 2026). In a Linux virtual machine on a Mac, ext4 on a fast disk, 30 000 files and one file of 1 GB: 0.4 to 0.5 seconds when little is written. While the app wrote to the large file all the time, 3.9 seconds was the longest: the file is read and then copied while the app is paused. Not measured: a hard disk, which is several times slower, btrfs, xfs, and a real app.

**How long one `rm` in the network trash lasts** (the same day). The clean-up asks where a folder is, then deletes up to 100 of its files with one `rm`. If somebody moves the folder in between, these may still go. In a Linux virtual machine on a Mac, 20 000 files of 2 bytes, one run each: 0.7 ms for an `rm` of 100 files, 2.5 ms for 500, 0.4 ms for 25. Large files take longer to delete; that was not measured, nor was a hard disk.

**The memory of the night clean-up** (31 December 2026). It keeps a mark for every file in the network trash in memory; on the second night, with long Cyrillic names, it took at its peak 108 MB for 20 000 files, 265 MB for 50 000 and 525 MB for 100 000 (a Linux virtual machine on a Mac), so the kernel is told to stop the clean-up first if the server runs out of memory.
