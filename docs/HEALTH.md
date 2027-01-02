# The health of the disks, for another program

`sudo /etc/tidyhome/tidyhome tidy health --json` looks at the disks and prints one line of JSON. It needs root, takes a few seconds, changes nothing, tells nobody and wakes no sleeping disk. It may be asked at any time, also while a night is at work.

Exit code 0: there is an answer, whatever stands in it. Anything else: there is none, and the reason is on stderr.

```json
{"version":"1.7.0","at":1798804065,"items":[
  {"kind":"array","id":"md0","name":"Family","state":"bad","words":["degraded"],"missing":1,"disks":["sda"],"job":"","done":null},
  {"kind":"files","id":"md0","name":"Family","state":"ok","words":[],"type":"btrfs","used":58,"free":1352450654208,"errors":0},
  {"kind":"disk","id":"sda","name":"Family, disk sda","state":"ok","words":[],"temp":38,"hours":1591,"moved":0,"unread":0,"test":"ok","asked":1798804062},
  {"kind":"mac","id":"87b3ad523765ff09","name":"Air","state":"ok","words":[],"share":"Copies","last":1798797010,"wrote":1798799569,"open":false}],
 "unknown":[]}
```

`at` is the second of the answer. An answer that is old, or has no `at`, says nothing about now.

`state` is `ok`, `warn`, `bad` or `unknown`. **`unknown` is not `ok`.** `words` say why, and there may be several. New words may come with a new version: go by `state`.

`unknown` at the end names what could not even be listed: `files`, `disks`, `macs`, and, if a file of TidyHome is missing, `checks` (the full check) and `copy` (the copy of the settings). Something may be missing in `items` then. An item that you know and that is not there, in an answer without `unknown`, is not on the server now.

| `kind` | One for each | `words` | Figures |
|---|---|---|---|
| `array` | array with a spare copy | `rebuild` (warn), `degraded`, `stopped`, `gone` | `missing`: how many disks; `job`: `check`, `rebuild` or nothing, and `done` of it in per cent |
| `files` | place where files lie: `/DATA` and all in `/media` | `filling` (warn), `full`, `readonly`, `silent`, `errors`, `unmounted`, `gone` | `used` in per cent, `free` in bytes, `errors`: what btrfs has counted, else `null` |
| `disk` | disk | `hot`, `worn`, `sectors` (all warn), `failing` | `temp` in °C; `hours` it has run; `moved`: sectors replaced; `unread`: sectors that cannot be read; `test`: its last self-test, `ok`, `failed`, `aborted`, `running`, `none` or `unknown`; `asked`: when it last told. 0 is "not told" |
| `scrub` | disk with btrfs, only with `VERIFY=1` | `mended`, `unfinished`, `overdue`: 40 days (all warn), `damaged`. `unfinished` beside another word: a newer check did not come to its end, and what the one before found still holds | the last full check of its files. `last`: when it ended, 0 for never; `found`: how many errors, `null` if that is not known; `running`: one is at work now |
| `check` | array, only with `VERIFY=1` | `unfinished`, `overdue` (both warn), `differ`; `unfinished` beside it as above | the last comparison of its copies. `last`, `running` as above; `found`: in how many sectors they differ |
| `copy` | the copy of the settings, only with `SETTINGS_COPY` | `uncopied`: the last one could not be made (warn), `outdated`: 7 days | `last`: when it was made, 0 for never |
| `ups` | UPS whose battery runs down much faster than it did, only with [zima-nut](https://github.com/morgunovtech/zima-nut) | `aging` (warn) | `times`: how many times as fast; `since`: the power cut it is compared with |
| `mac` | Time Machine image in a shared folder | `first`: the first copy goes on (ok), `late`: 7 days (warn), `old`: 30 days | `last`: the end of the last copy, 0 for none, `null` for not known; `wrote`: when its folder was last written to; `open`: the image is open now |

No `ups` in the answer does not mean that the battery is well: zima-nut speaks only when it is sure that it is not, and it can judge only after two long power cuts.

On a USB disk `readonly` and `silent` are `warn`: it may be meant so.

`name` is as on the home screen; `id` of a disk may change with a restart of the server.
