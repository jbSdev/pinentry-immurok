# Contributing

Issues and pull requests are welcome. For anything security-sensitive, see
[SECURITY.md](SECURITY.md) first.

## Checks

```sh
nix fmt                 # format the Nix files (nixfmt)
nix flake check -L      # shellcheck, protocol tests, home-manager eval, formatting
```

Without Nix, you need bash, shellcheck and shfmt:

```sh
tests/protocol.sh
shellcheck pinentry-immurok tests/protocol.sh tests/stubs/*
shfmt -d pinentry-immurok tests/protocol.sh tests/stubs
```

None of this needs an immurok device or a running gpg-agent: the tests drive
the script with Assuan transcripts against the stub `imk` and pinentry in
`tests/stubs`.

## Changes to the script

- Add a case to `tests/protocol.sh` for new behaviour, especially anything that
  decides between the immurok and the fallback.
- Never let the passphrase reach a command line, the environment or the debug
  log. The `debug log never contains the secret` test guards the log.
- Keep it a single dependency-free bash script; the manual install depends on
  that.
- Update the configuration and option tables in `README.md`.
- Add an entry under `Unreleased` in `CHANGELOG.md`.

## Testing with a device

Run the built script against your real setup without printing the passphrase:

```sh
nix build
printf '%s\n' "SETKEYINFO n/<KEYGRIP>" GETPIN BYE | ./result/bin/pinentry-immurok | grep -c '^D '
```

Approve on the device and it prints `1`. If the password dialog opens
instead, the device path failed; turn on `debug yes` to see why.
