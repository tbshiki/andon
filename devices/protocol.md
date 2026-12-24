# Protocol between the bridge and a device

The state of andon reaches a device in two steps. This document covers the second one.

1. **andon → bridge:** andon writes `%LOCALAPPDATA%\andon\device\state.json` (format `v: 1`).
2. **bridge → device:** the bridge reads that file and sends JSON to the device, one message per line.

The messages do not contain screen size, number of rows, colors or fonts. The device decides those, so the bridge and the protocol are the same for every device.

## Transport

- USB serial only. Messages are UTF-8 JSON, separated by a newline (`\n`).
- The bridge splits each line into 32-byte pieces and waits 20 ms between them, because the USB receive buffer of the ESP32-S3 is small and overflows otherwise. With the resolution of the Windows timer, this gives about 1 KB per second (about 4 seconds for a state with 15 sessions).
- A line is at most 16384 bytes. The bridge does not send a longer state, and logs that. A device discards a longer line up to the next newline.
- When there are too many sessions to fit in a line, andon leaves out rows from the end of `rows`. `alert` and `pending` still count every session, so they can be larger than what `rows` shows. A count of hidden rows that a device makes from `rows` does not include the rows that andon left out.

## Identification

Opening a COM port of an Espressif USB device (VID 303A) is not enough for the bridge to send the state. It asks the device to identify itself first, and sends only to a device that answers. Otherwise, the names and folders of the sessions would reach any ESP32 board that is plugged in for another purpose.

The bridge sends:

```json
{"t":"who"}
```

The device answers, followed by a newline:

```json
{"t":"hello","device":"cores3","proto":1}
```

- `device` is the name of the device: up to 32 letters, digits, `.`, `_` and `-`, starting with a letter or a digit. It is only written to the log.
- `proto` is the version of this protocol, currently 1. The bridge does not check it yet.
- The bridge repeats the question every second, because a device that is still booting misses it, and gives up after 8 seconds.
- After giving up, the bridge leaves the port alone until it disappears from the list of ports, so that it does not get in the way of other uses of the board. In case it missed that, it tries once every 5 minutes.
- If the port cannot be opened (another program is using it, or it was just plugged in), the bridge tries again after 15 seconds.
- The bridge skips lines that are not JSON, such as boot messages.
- A device does not identify itself again after a reboot. The bridge asks again when it reconnects.

## Messages

### State

```json
{"t":"state","state":{ ...contents of state.json... }}
```

The bridge sends it when state.json changes (including a change of case only), when it connects, and every 30 seconds, so that a device recovers from a missed line or a reboot.

Before sending, the bridge checks that state.json is a JSON object without raw control characters. A raw newline would split the line, and a raw 0x03 would stop MicroPython (Ctrl+C).

| Field | Meaning |
| --- | --- |
| `lang` | Language of andon: `ja` or `en`. A device uses it for its own texts. andon before 0.7.0 does not send it, and is Japanese |
| `now` | Unix time when andon wrote the file. It can be old; a device uses it only until the first heartbeat |
| `alert` | `waiting`, `done`, `busy` or `none` |
| `pending` | Number of sessions that are waiting or done. Sessions that the user ignored, and waiting sessions that the user has looked at, are not counted here or in `alert` |
| `rows` | The sessions, in display order |

Each item of `rows`:

| Field | Meaning |
| --- | --- |
| `key` | Identifies the session |
| `rank` | 0: waiting or stopped on an error, 1: done, 2: busy, 3: idle. A session that the user ignored, and a waiting session that the user has looked at, are 3 |
| `style` | Row color: the number 0 to 3, `"shell"`, `"seen"` (waiting, looked at but not answered) or `"ignored"` (ignored by the user, in any status). It is the same as `rank` except for these three |
| `status` | The status as a code: `permission`, `request` (a permission request from Codex), `question`, `waiting` (waiting for something else), `error`, `done`, `busy`, `shell`, `idle`, `idleServer`, `idleShell`, or an empty string if andon does not know the status. It is the status of the session itself: `style` tells whether the user ignored it or has looked at it. Use this, not the text, to decide what to do. andon before 0.7.0 does not send it |
| `label` | Text of the status, always in Japanese, for device programs written before 0.7.0 |
| `text` | Text of the status in the language of andon. Left out when it is the same as `label` |
| `agent` | Text of the agent mark, such as `Claude` or `Codex` |
| `name` | Name of the session |
| `folder` | Working folder |
| `since` | Unix time when the status changed, or `null` |
| `unread` | Whether the session has not been looked at yet |

A device ignores fields it does not know, shows an unknown `style` in the idle color, and replaces a value of the wrong type with a default (3 for `rank`, an empty string, or 0).

### Heartbeat

```json
{"t":"hb","now":1800000000}
```

- The bridge sends it every 2 seconds, and before the state when it connects. It sends nothing while there is no valid state.json (the display is turned off, or andon is not running).
- `now` is the clock of the PC, in Unix time. Devices have no clock, and use it to work out elapsed times.
- A device shows that it is waiting for a connection when nothing has arrived for 6 seconds. After the first state, any received byte counts, so that a long state line does not trigger this.

## What a device does

- Plays the sound twice when a session starts waiting (`rank` 0), and once when a busy or idle session becomes done (`rank` 1). It stays silent while muted.
- Blinks the rows that are waiting or done.
- Ignores a line it cannot read, and keeps showing what it had.
- Drops the state and shows that it is waiting for a connection if drawing fails 5 times in a row. A frozen list would look connected and hide new requests. The next state from the bridge brings the list back.
