# How the figures in the README were measured

**The work of the browser** (29 December 2026). The web page of ZimaOS 1.8.1 with the demo server of this repository, headless Chrome on a Mac, a window of 1440 × 900. After 8 seconds of settling, 30 seconds of `TaskDuration` from the DevTools protocol (processor time of the page's main thread). The stock screen is the same page opened with `?native`. The figures of CPU, memory and network change every 2 seconds on both. Both pages ran at the same time in separate browsers.

| Run | Stock screen | TidyHome |
|---|---|---|
| 1 | 476 ms | 131 ms |
| 2 | 523 ms | 130 ms |
| 3 | 538 ms | 158 ms |

Not measured: the work of the graphics chip, other browsers, a phone. The page itself still runs under TidyHome, so the server answers it as before.

**The work of the server.** Processor time of the service on a ZimaBoard 2 with ZimaOS 1.8.1, on the private version this project was made from: 0.81 % of one core with the screen open (over 120 seconds) and about 0.06 % with nobody looking (measured on a slightly earlier build; the idle part has not changed since). TidyHome itself has not been measured on a ZimaBoard yet. This version in a virtual Linux machine: 0.06 % and 0.35 %, 1.6 MB of memory. This is work on top of what ZimaOS does itself.
