# How it works

## gpg-agent and pinentry

gpg-agent never asks for a passphrase itself. It starts the program named by
`pinentry-program` and talks to it over the
[Assuan protocol](https://www.gnupg.org/documentation/manuals/assuan/), one
line per command, on the program's stdin and stdout. A typical unlock looks
like this (`>` is gpg-agent, `<` is the pinentry):

```
< OK Pleased to meet you
> OPTION ttyname=/dev/pts/3
< OK
> SETKEYINFO n/FEDCBA9876543210FEDCBA9876543210FEDCBA98
< OK
> SETDESC Please enter the passphrase to unlock the OpenPGP secret key ...
< OK
> GETPIN
< D correct horse battery staple
< OK
> BYE
< OK closing connection
```

`SETKEYINFO` names the key by its *keygrip*. The `n/` prefix marks a normal
GPG key and `s/` an SSH key held by gpg-agent. `GETPIN` is the only command
that shows a window. The passphrase comes back as a `D` line, with `%`, CR
and LF percent-encoded.

## The proxy

pinentry-immurok starts the fallback pinentry as a coprocess and copies every
command to it, then relays its reply (status and data lines, up to `OK` or
`ERR`) back to gpg-agent. Because a pinentry only opens a window on `GETPIN`,
the fallback stays invisible as long as pinentry-immurok answers `GETPIN`
itself.

It watches three commands:

| Command | Effect |
|---|---|
| `SETKEYINFO <x>/<keygrip>` | remembers the keygrip (`--clear` forgets it) |
| `SETERROR …` | gpg-agent is retrying after a wrong passphrase, so the fallback asks from now on |
| `SETREPEAT` | a new passphrase is being set (confirm field), so the fallback asks |

and decides on `GETPIN`:

| Condition | Answer |
|---|---|
| keygrip is in the config, no retry, no `SETREPEAT` | run `imk run --agent -- imk get <reference>`; on success reply `D <passphrase>` / `OK` and don't forward the command |
| `imk` exits non-zero (77 = cancelled or timed out, 1 = error such as `NOT_CONNECTED`) | forward `GETPIN` to the fallback |
| anything else | forward `GETPIN` to the fallback |

So a wrong secret on the device costs one failed attempt: gpg-agent sends
`SETERROR` and the next `GETPIN` goes to the fallback.

## Why `imk run --agent`

The obvious call is `imk get imk://api/gpg`, which the immurok CLI documents as
"triggers a fingerprint gate". On firmware 1.9.3 it fails instantly instead.
The daemon log shows why (frames shortened; `0x61` is `KEY_READ`):

```
Socket request: GET:api:gpg
BLE TX: cmd=0x61                    read api entry, offset 0
BLE RX: [00 a0 00 …]                OK at once: offset 0..31 is the entry's *name*
BLE TX: cmd=0x61                    chunk loop: offset 0
BLE RX: [00 a0 00 …]
BLE TX: cmd=0x61                    chunk loop: offset 32, the *secret*
BLE RX: [11]                        WAIT_FP: the device wants a finger now
                                    → daemon replies ERROR:READ_FAILED:0x11
Fingerprint match: page_id=0        (you touch)
FP match → no auth context, ignoring
```

The daemon (`handle_get_api` in `crates/immurok-daemon/src/socket.rs`, still
the same in app-linux-rs 0.9.4) opens the fingerprint gate on a read at offset
0. Firmware 1.9 serves the name part of an entry without a touch, so that read
succeeds immediately and the daemon believes no touch is needed. The device
only asks for one when the chunk loop reaches the secret at offset 32. The loop
treats the `WAIT_FP` reply as an error, `imk` exits 1, and the touch that
follows has nothing waiting for it.

A read *does* succeed if the device matched a fingerprint in the last ~10
seconds, because the device then lets reads through without asking. `imk run
--agent` provides exactly that touch:

1. `imk` sends `AGENT_APPROVE:<command>` to the daemon. The session agent shows
   the approval dialog, and the daemon asks the device for a fingerprint.
2. You touch. The approval succeeds, and the device lets reads through for the
   next ~10 seconds.
3. `imk` runs the wrapped `imk get …`. All its chunks, including the secret,
   come back inside that window.

The approval also lets every `sudo` through without a touch for 10 seconds;
see [SECURITY.md](../SECURITY.md). A daemon fix would be to open the gate on
the secret chunk (offset 32) instead of offset 0. Once a released app does
that, pinentry-immurok could call `imk get` directly.

## Timing

- Device not connected: `imk` fails at once and the fallback opens with no
  delay.
- Device connected: the approval dialog waits up to 30 s. Cancel ends it at
  once.
- gpg-agent caches the passphrase after any successful unlock, whichever path
  supplied it.
