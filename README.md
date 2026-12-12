# pinentry-immurok

[![check](https://github.com/jbSdev/pinentry-immurok/actions/workflows/check.yml/badge.svg)](https://github.com/jbSdev/pinentry-immurok/actions/workflows/check.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![NixOS unstable](https://img.shields.io/badge/NixOS-unstable-5277C3.svg?logo=nixos&logoColor=white)](https://nixos.org)

Unlock your GPG keys with a touch on the [immurok](https://github.com/immurok)
fingerprint key, and get your normal password prompt when the key isn't there.

pinentry-immurok is a [pinentry](https://gnupg.org/related_software/pinentry/)
for `gpg-agent`. When gpg-agent needs the passphrase of a key you configured, it
asks the immurok. You approve with your fingerprint, and the passphrase stored on
the device goes to gpg-agent. In every other case your regular pinentry asks as
usual: the device is off or out of range, you cancel, the key isn't configured,
or the passphrase on the device is wrong.

It was written for [`pass`](https://www.passwordstore.org/) in the browser
(passff, browserpass), but it works for anything that goes through gpg-agent:
`gpg --decrypt`, commit signing, mail clients.

> [!NOTE]
> This is an unofficial community project. It is not affiliated with or
> endorsed by immurok.

## How it works

```
pass / gpg ──► gpg-agent ──Assuan──► pinentry-immurok ──► pinentry-gnome3 (fallback)
                                            │
                                            │ GETPIN for a configured key
                                            ▼
                          imk run --agent -- imk get imk://api/<name>
                                            │
                                            │ approval dialog + fingerprint
                                            ▼
                                 immurok daemon ──BLE──► device
```

pinentry-immurok sits between gpg-agent and a real pinentry and passes the
conversation through unchanged. It only steps in when gpg-agent asks for a
passphrase (`GETPIN`) for a key listed in its config:

1. It runs `imk run --agent -- imk get imk://api/<name>`. The immurok shows an
   approval dialog naming that command, and the device waits for your finger.
2. On a match, the secret is read from the device and sent to gpg-agent. No
   window opens.
3. If `imk` fails (device off, out of range, Cancel, 30 s timeout), the
   `GETPIN` goes to the fallback pinentry, which asks as usual.

gpg-agent still caches the passphrase (10 minutes by default), so you touch
once per cache period, not once per password.

More detail, including why the read goes through `imk run --agent`, is in
[docs/how-it-works.md](docs/how-it-works.md).

## Requirements

- An immurok device. Tested with firmware 1.9.3.
- The immurok Linux app ([`immurok/app-linux-rs`](https://github.com/immurok/app-linux-rs)):
  the daemon, the session agent (approval dialogs) and the `imk` CLI, paired
  with your user. 0.9.4 or newer is recommended, see [Security](#security). On NixOS,
  [immurok-nix](https://github.com/jbSdev/immurok-nix) packages it.
- GnuPG 2.2 or newer, and bash 4.3 or newer.
- A regular pinentry for the fallback: `pinentry-gnome3`, `pinentry-qt`,
  `pinentry-gtk-2` or `pinentry-curses`.

## Install

### Nix flake with home-manager

```nix
inputs.pinentry-immurok = {
  url = "github:jbSdev/pinentry-immurok";
  # url = "github:jbSdev/pinentry-immurok/v0.1.0";   # pin a release
  inputs.nixpkgs.follows = "nixpkgs";
  inputs.home-manager.follows = "home-manager"; # only used by the checks
};
```

```nix
{ inputs, ... }: {
  imports = [ inputs.pinentry-immurok.homeModules.default ];

  services.gpg-agent.enable = true;
  programs.pinentry-immurok = {
    enable = true;
    keys = {
      # keygrip (gpg -K --with-keygrip)        secret on the immurok
      "0123456789ABCDEF0123456789ABCDEF01234567" = "imk://api/gpg";
      "FEDCBA9876543210FEDCBA9876543210FEDCBA98" = "imk://api/gpg";
    };
  };
}
```

The module writes `~/.config/pinentry-immurok/config` and sets
`services.gpg-agent.pinentry.package`. The flake also exports
`packages.<system>.pinentry-immurok` and `overlays.default` (adds
`pkgs.pinentry-immurok`). For the author's complete NixOS setup, see
[docs/nixos.md](docs/nixos.md).

### Manual

It is a single bash script:

```sh
install -Dm755 pinentry-immurok ~/.local/bin/pinentry-immurok
install -Dm644 examples/config ~/.config/pinentry-immurok/config   # then edit it
echo "pinentry-program $HOME/.local/bin/pinentry-immurok" >> ~/.gnupg/gpg-agent.conf
```

`pinentry-program` needs an absolute path, because gpg-agent does not expand
`~`. Remove any other `pinentry-program` line.

## Setup

1. **Store the passphrase on the device** as an API secret, from
   `immurok-cli key add api` or the Keys page in `immurok-gui`. Name it, for
   example, `gpg`; you will refer to it as `imk://api/gpg`. Secrets are at most
   128 bytes of UTF-8.
2. **Find the keygrips** gpg-agent will ask about:
   ```sh
   gpg -K --with-keygrip
   ```
   Decryption (`pass`) uses the encryption subkey (`[E]`), signing uses the `[S]`
   key. Listing every key that shares the passphrase is the simplest choice.
3. **Configure** them, either with the home-manager `keys` option or in
   `~/.config/pinentry-immurok/config`:
   ```
   key FEDCBA9876543210FEDCBA9876543210FEDCBA98 imk://api/gpg
   ```
4. **Restart gpg-agent.** This also forgets cached passphrases:
   ```sh
   gpgconf --kill gpg-agent
   ```
5. **Test:** `pass show <entry>` or `echo test | gpg --clearsign`. The immurok
   dialog should show `imk get imk://api/gpg`; touch the device and the
   command finishes without a password prompt.

## Behaviour

| Situation | What you see |
|---|---|
| Configured key, device connected | immurok approval dialog; touch and you're done |
| You press Cancel, or don't touch within 30 s | the fallback password dialog |
| Device off, out of range, or daemon stopped | the fallback password dialog, right away |
| Passphrase on the device is wrong | gpg-agent retries and the fallback asks |
| Key not in the config (other keys, SSH keys in gpg-agent) | the fallback, unchanged |
| Setting a new passphrase (`gpg --change-passphrase`) | the fallback, unchanged |

## Configuration

The config file is `$PINENTRY_IMMUROK_CONFIG`, or
`${XDG_CONFIG_HOME:-~/.config}/pinentry-immurok/config`. It has one directive
per line, `#` starts a comment, and it is parsed, never sourced. See
[examples/config](examples/config).

| Directive | |
|---|---|
| `key <KEYGRIP> <imk-reference>` | Answer `GETPIN` for this key from the immurok. Repeat it for each key. |
| `fallback <path>` | The pinentry for everything else. Default: the first of `pinentry-gnome3`, `pinentry-qt`, `pinentry-gtk-2`, `pinentry-gtk`, `pinentry-curses`, `pinentry-tty` in `PATH`. |
| `imk <path>` | The `imk` binary. Default: `imk` from `PATH`. |
| `debug yes` | Log decisions (never the passphrase) to `${XDG_STATE_HOME:-~/.local/state}/pinentry-immurok/log`. `PINENTRY_IMMUROK_DEBUG=1` does the same. |

With no config file, or no matching key, pinentry-immurok is a plain
passthrough to the fallback.

### home-manager options

| Option | Default | |
|---|---|---|
| `programs.pinentry-immurok.enable` | `false` | |
| `package` | `pkgs.pinentry-immurok` | |
| `keys` | `{ }` | Keygrip → `imk://` reference. |
| `fallback` | `pkgs.pinentry-gnome3` | |
| `imkPackage` | `programs.immurok.package` if an immurok module is imported, else `null` (use `PATH`) | |
| `debug` | `false` | |
| `setGpgAgentPinentry` | `true` | Sets `services.gpg-agent.pinentry.package`. |

## Using it with pass in the browser

[passff](https://github.com/passff/passff) and
[browserpass](https://github.com/browserpass/browserpass-extension) run `pass`
through their native messaging hosts, and `pass` runs `gpg`, which asks
gpg-agent. Nothing needs configuring in the browser: once gpg-agent uses
pinentry-immurok, filling a password asks for a touch.

## Troubleshooting

- **Still asked for the password.** Turn on `debug yes` (or the `debug` option)
  and look at `~/.local/state/pinentry-immurok/log`. It records the keygrip
  gpg-agent asked about and the `imk` exit code: 77 means the approval was
  cancelled or timed out, 1 means an error such as `NOT_CONNECTED`. If the
  keygrip isn't in your config, add it.
- **No dialog appears.** The dialogs come from the immurok session agent:
  `systemctl --user status immurok-session-agent`.
- **Device side:** `immurok-cli status`, and `immurok-cli logs` or
  `journalctl -u immurok-daemon`.
- **Nothing changes after editing the config.** gpg-agent is still using a
  cached passphrase. Clear the cache with
  `gpg-connect-agent reloadagent /bye`.
- **gpg-agent uses another pinentry.** Check `gpgconf --list-options gpg-agent | grep pinentry-program`.

## Known issues

- **`imk get imk://api/…` on its own does not work on firmware 1.9.** The device
  waits for the touch only when the secret part of the entry is read, but the
  daemon (app-linux-rs up to at least 0.9.4) expects it on the first part,
  gives up, and the touch arrives with nothing waiting for it.
  pinentry-immurok works around this by reading inside `imk run --agent`,
  whose touch lets reads through for the next ~10 s. Details in
  [docs/how-it-works.md](docs/how-it-works.md#why-imk-run---agent).
- **An approval also lets `sudo` through without a touch for 10 s.** This is
  how the daemon treats every `imk run --agent` approval.
- **The dialog shows the command** (`imk get imk://api/gpg`), not which key is
  being unlocked.

## Security

The passphrase lives on the immurok and is released only after a fingerprint
match. Any program running as you can ask for it, but it needs your touch, and
the dialog shows the request. This does not defend against malware already
running as your user. Before app-linux-rs 0.9.4, the daemon wrote every secret
read from the device into its log in hex. Read [SECURITY.md](SECURITY.md)
before you use this.

## Tested on

- NixOS 26.11 (unstable) with home-manager, on Hyprland
- GnuPG 2.4.9, pinentry-gnome3 1.3.2
- immurok firmware 1.9.3, app-linux-rs 0.9.0
- pass with passff in Firefox

## Related projects

- [pinentry-touchid](https://github.com/jorgelbg/pinentry-touchid): Touch ID and
  the macOS Keychain, falling back to pinentry-mac.
- [pinentry-op](https://github.com/codegeek/pinentry-op): passphrases from
  1Password, mapped per keygrip.
- [pinentry-biometric](https://github.com/kriuchkov/pinentry-biometric): Touch ID
  on macOS, with a written threat model.
- [immurok-nix](https://github.com/jbSdev/immurok-nix): NixOS and home-manager
  modules for the immurok app.

## Development

```sh
nix flake check -L      # shellcheck, protocol tests, home-manager eval, formatting
nix develop             # shellcheck, shfmt, nixfmt
tests/protocol.sh       # protocol tests without Nix; needs no device
nix fmt
```

The protocol tests drive the script with Assuan transcripts against stub `imk`
and pinentry programs in `tests/stubs`. See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
