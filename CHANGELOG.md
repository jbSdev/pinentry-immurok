# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
uses [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.1.0] - 2026-12-11

First public release.

### Added

- `pinentry-immurok`, an Assuan proxy in front of a regular pinentry. It
  answers `GETPIN` for configured keys from an immurok API secret, through
  `imk run --agent -- imk get`.
- Falls back to the regular pinentry when the device is off, the approval is
  cancelled or times out, the passphrase is wrong, a new passphrase is being
  set, or the key isn't configured.
- Config file with `key`, `fallback`, `imk` and `debug` directives. It is
  parsed, never sourced.
- Optional debug log of decisions, which never contains the passphrase.
- Nix flake: package, overlay and home-manager module
  (`programs.pinentry-immurok`).
- Protocol tests against stub `imk` and pinentry programs, and a home-manager
  evaluation check.

[Unreleased]: https://github.com/jbSdev/pinentry-immurok/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/jbSdev/pinentry-immurok/releases/tag/v0.1.0
