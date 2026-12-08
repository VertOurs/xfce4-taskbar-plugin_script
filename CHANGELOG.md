# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

## [2.0.0] - 2026-12-08

A rewrite. Version 1.0.0 no longer worked (upstream dropped `autogen.sh` in
0.5.1) and installed the plugin where the Debian and Ubuntu panels could not
load it. The audit is in `docs/AUDIT-INITIAL.md`, the outside review of this
version in `REVIEW.md`.

With this release the project enters maintenance mode: it works and is
tested by CI, but it is not under active development (see the README).

### Added
- `install.sh`, which installs the plugin from the distribution's
  repositories when they have it, from a third-party source (AUR, MLO,
  Xubuntu PPA) if the user chooses it, or by building a pinned release.
- Support for the Debian, Ubuntu, Arch, Fedora/RHEL, openSUSE, Mageia and
  Solus families; aerynOS and NixOS are detected and explained.
- Source builds of 0.5.1 (meson) or 0.4.2 (autotools), chosen from the
  available `libxfce4windowing`, with a commit check of the fetched tag.
- A manifest of installed files: idempotent runs, upgrades that remove
  stale files, `--uninstall`, and an offer to switch to the distribution
  package once it exists.
- Options `--method`, `--plugin-version`, `--source-url`, `--uninstall`,
  `--dry-run`, `--yes`, `--no-refresh`, `--force`, `--keep-work-dir`,
  `--verbose`, `--version`; documented exit codes.
- Detection and removal of the files installed by 1.x.
- 135 bats unit tests, a container integration test (as root or as a user
  with `sudo`), and a CI matrix of 16 jobs on 10 distribution images, run
  weekly as well; `Makefile`; `docs/DESIGN.md`, `SECURITY.md`,
  `CONTRIBUTING.md`; Dependabot for the pinned GitHub Actions.
- Hardening of source builds: only the plugin's own files, as regular
  files, without setuid bits or group or world write; copy of the manifest
  entries only; prefix limited to `/usr` and `/usr/local`; build without
  the caller's compiler and linker variables; commit verified before
  checkout; crash-safe install state.
- A repository that cannot be read stops the installer instead of being
  taken for "the plugin is not packaged".

### Changed
- The plugin is installed into the libdir of `libxfce4panel-2.0`
  (multiarch on Debian, `lib64` on Fedora) instead of `/usr/lib`.
- Builds run as the user and install through a staging directory; only the
  final copy runs as root.
- `script.sh` is now a deprecated wrapper around `install.sh`.

### Removed
- The `ping` connectivity check (blocked by many networks; the first
  download now fails with a clear message instead).
- `nala` support: `apt-get` has a stable interface for scripts, `nala` does
  not.

### Fixed
- Installation on Debian and Ubuntu: the panel now finds the plugin.
- The build of upstream releases after 0.5.0 (meson).
- The fixed, predictable `/tmp/xfce4-docklike-plugin` work directory.

## [1.0.0] - 2026-09-18

### Added
- Internet connectivity check before proceeding
- Sudo privilege verification using `sudo true`
- Automatic detection of `nala` vs `apt`
- SPDX license identifier in script header
- `.gitignore` for common editor artifacts
- CI workflow running ShellCheck on every push and pull request

### Changed
- Package manager variable quoted to prevent word splitting
- Build steps (`autogen.sh`, `make`) run without root; only `make install` uses sudo
- Clone directory path extracted into a `PLUGIN_DIR` variable
- Error messages routed to stderr
- Conditions rewritten as negatives for early-exit clarity

### Fixed
- Script no longer continues silently after a failed command (`set -euo pipefail`)
- Re-runs no longer fail due to a leftover clone directory in `/tmp`

[Unreleased]: https://github.com/VertOurs/xfce4-taskbar-plugin_script/compare/v2.0.0...HEAD
[2.0.0]: https://github.com/VertOurs/xfce4-taskbar-plugin_script/compare/v1.0.0...v2.0.0
[1.0.0]: https://github.com/VertOurs/xfce4-taskbar-plugin_script/releases/tag/v1.0.0
