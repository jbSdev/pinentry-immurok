# Security policy

pinentry-immurok trades typing a passphrase for a fingerprint touch. It does
not make your GPG key stronger. Read this before deciding whether that trade
fits you.

## Threat model

**Where the passphrase lives**

- On the immurok, as an API secret. The device releases it only after a
  fingerprint match, or during its ~10 s window after one (see below).
- In gpg-agent's memory while it is cached. This is the same as with any
  pinentry, and the cache timeouts (`default-cache-ttl`, `max-cache-ttl`) still
  apply.
- Briefly in this program: it arrives over a pipe from `imk`, is kept in a
  shell variable, and is written to gpg-agent with bash's built-in `printf`.
  It never appears in a command line, the environment, or the debug log.

**Who can ask for it**

- Any process running as your user can run this program or `imk get`. Each
  request still needs a touch, and the approval dialog shows the command being
  approved. Only touch when you expect a prompt.
- After **any** fingerprint match (sudo, an SSH signature, an OTP code, this
  program), the device lets reads through for about 10 seconds without
  another touch. A process running as you could read the secret silently in
  that window. This is how the device works, not something this program can
  change.

**What it does not protect against**

- Malware already running as your user. Such a process can also read
  gpg-agent's cache, record what you type into the fallback pinentry, or wait
  for the 10 s window. Touch-to-unlock is about convenience without a weaker
  passphrase, not about isolation.
- Someone who has both the device and an enrolled finger.

**What you keep**

- The fallback pinentry always works, so losing the device never locks you out
  of your key.
- The key itself stays protected by its passphrase, wherever you back it up.

## Known issues in the immurok app

- **Secrets in the daemon log (app-linux-rs before 0.9.4).** The daemon logged
  every BLE frame in hex at its default level, including each secret read from
  the device. The passphrase ends up in `/var/log/immurok/daemon.log`, and
  `immurok-cli logs` (`SUBSCRIBE:LOG`) handed the recent log to any user with
  an active login session. 0.9.4 logs frames only with `--debug`. If you used
  pinentry-immurok with an older version:
  1. upgrade the app,
  2. delete the old log,
  3. treat the passphrase as exposed: change it with
     `gpg --change-passphrase <key-id>` and store the new one on the device.

  Never run the daemon with `--debug` while using this program.
- **sudo pre-authorisation.** Every `imk run --agent` approval, including the
  one this program asks for, lets every `sudo` by the owner through without a
  touch for the next 10 seconds.

## Scope

This repository covers the `pinentry-immurok` script (its Assuan handling, the
config parser, and how it handles the passphrase) and the Nix package and
home-manager module.

Bugs in the immurok app itself (daemon, `imk`, approval dialogs) or in the
device firmware belong upstream at
[immurok/app-linux-rs](https://github.com/immurok/app-linux-rs). If you are not
sure which side a problem is on, report it here privately and it will be
forwarded.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's
[private vulnerability reporting](https://github.com/jbSdev/pinentry-immurok/security/advisories/new)
and include the pinentry-immurok version, your GnuPG and immurok app versions,
and the relevant part of your configuration.

You should get a reply within a week. Fixes are released as a new tag and
noted in [CHANGELOG.md](CHANGELOG.md).

## Supported versions

Only the latest release and `main` receive fixes.
