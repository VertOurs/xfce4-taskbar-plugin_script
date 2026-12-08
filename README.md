# xfce4-docklike-installer

[![CI](https://github.com/VertOurs/xfce4-taskbar-plugin_script/actions/workflows/ci.yml/badge.svg)](https://github.com/VertOurs/xfce4-taskbar-plugin_script/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSE)

Installs the Xfce panel plugin
[Docklike Taskbar](https://docs.xfce.org/panel-plugins/xfce4-docklike-plugin/start)
(`xfce4-docklike-plugin`) the right way for the distribution it runs on:

1. **from your distribution's repositories** when they have it (most do in 2026);
2. otherwise **from a known third-party source** (AUR, Mageia's MLO, the Xubuntu
   PPA), only if you choose it after reading what it implies;
3. otherwise **by building a pinned upstream release**, verified by commit id,
   installed where the panel actually loads plugins, and removable cleanly.

It never rebuilds a plugin your package manager can provide.

## Do you need this?

Probably not if your distribution packages the plugin: install it with your
package manager. The installer exists for the releases that do not, and to
pick the right path on any of them without reading this table.

| Distribution | What the installer does | Tested |
|---|---|---|
| Debian 13 and later | Installs the Debian package | CI |
| Debian 12 | Builds release 0.4.2 | CI |
| Ubuntu 25.04 and later | Installs the Ubuntu package | CI |
| Ubuntu 22.04, 24.04, Linux Mint 21, 22 | Offers the PPA `xubuntu-dev/extras`, or builds 0.4.2 (default) | CI (build, as root and as a user); PPA not tested; Mint not tested |
| Arch Linux and derivatives | Installs the package from `[extra]`; offers the AUR (`-git`) only if `[extra]` lacks it | CI (package, build, and AUR forced with `--method third-party`) |
| Fedora 43 and later | Installs the Fedora package | CI (package; build as root and as a user) |
| RHEL rebuilds (Alma, Rocky) | Points to EPEL, or builds from source | Unit tests only |
| openSUSE Tumbleweed, Slowroll | Installs the openSUSE package | CI (Tumbleweed) |
| openSUSE Leap 16.0 | Installs the openSUSE package | CI |
| openSUSE Leap 15.6 | Installs the package from Backports if enabled, otherwise builds | Not tested |
| Mageia 10 and later | Installs the Mageia package | CI |
| Mageia 9 (end of life since 2026-09-30) | Offers the community MLO repository, or builds 0.4.2 (default); upgrading to Mageia 10 is better | Dry run only; MLO not tested |
| Solus | Installs the Solus package | Unit tests only |
| aerynOS | Stops with an explanation: aerynOS ships no Xfce | Unit tests only |
| NixOS | Out of scope: use `xfce.xfce4-docklike-plugin` from nixpkgs | |

"CI" means a job of [the CI matrix](.github/workflows/ci.yml) installs the
plugin in a fresh container (as root, or as a regular user with `sudo` where
it says "as a user"), checks that the panel can load it, runs the installer
again (it must do nothing), uninstalls and checks that nothing is left.
"Dry run only" means the decision path was run against the real package
manager, without installing. "Unit tests only" means the logic is tested
with recorded or documented package-manager output, never on a real system.

## Quick start

```bash
git clone https://github.com/VertOurs/xfce4-taskbar-plugin_script.git
cd xfce4-taskbar-plugin_script
./install.sh --dry-run   # show the plan, change nothing
./install.sh             # do it; asks before anything that matters
```

Then restart the panel (`xfce4-panel --restart`) and add "Docklike Taskbar"
from *Panel > Add New Items*.

Run it as your regular user: it asks for `sudo` (or `doas`) up front, before
changing anything, and builds as you. `sudo` may ask again if a long build
outlives its cached credentials.
Requirements: Bash 4.4 or later, and the usual base tools (`awk`, `sed`,
`grep`, `sort`, `mktemp`). The source build installs its own dependencies.

## Usage

```
./install.sh [OPTIONS]
```

| Option | Effect |
|---|---|
| `-m`, `--method METHOD` | `auto` (default), `repo`, `third-party` or `source` |
| `--plugin-version V` | release to build: `0.5.1` or `0.4.2` (default: chosen from your libraries); implies `--method source` |
| `--source-url URL` | git URL to fetch the release from (default: upstream GitLab); the pinned commit is verified whatever the URL; URLs carrying credentials are refused; implies `--method source` |
| `--uninstall` | remove the plugin package (whoever installed it) or this script's source build, and files left by version 1.x |
| `-n`, `--dry-run` | print every command that would change the system, run none of them |
| `-y`, `--yes` | ask nothing, take the default answers (never a third-party source) |
| `--no-refresh` | do not refresh the package metadata first |
| `--force` | rebuild an existing source build; overwrite conflicting files |
| `--keep-work-dir` | keep the temporary build directory |
| `-v`, `--verbose` | print each command before running it |
| `-h`, `--help`, `-V`, `--version` | help, version |

`--opt=value` works as well as `--opt value`.

### Exit status

| Code | Meaning |
|---|---|
| 0 | success, or nothing to do |
| 1 | error (a command failed, integrity check failed...) |
| 2 | invalid command line |
| 3 | unsupported system, or nothing installable with the chosen method |
| 4 | aborted (by the user, or a question could not be asked without a terminal) |
| 5 | conflicting files: refused to overwrite files it did not install |

### Environment

| Variable | Effect |
|---|---|
| `DOCKLIKE_SOURCE_URL` | default for `--source-url`, checked the same way; unlike the option, it does not imply `--method source` |
| `NO_COLOR` | disable colours |
| `DOCKLIKE_OS_RELEASE_FILE` | for tests: read this file instead of `/etc/os-release` |

Other options are deliberately not read from the environment: a stray
`DRY_RUN` or `ASSUME_YES` exported in your shell cannot change what the
installer does.

## What a source build does

When no package is available (or with `--method source`):

1. Chooses the release: **0.5.1** (meson) when `libxfce4windowing` 4.19.4 or
   later is available, otherwise **0.4.2** (autotools, libwnck), the last
   release that builds on Debian 12 and Ubuntu 22.04/24.04 (and Mageia 9).
2. Installs the build dependencies with your package manager, after showing
   them and asking.
3. Fetches the release tag and **checks that it is the expected commit**;
   anything else stops the installation before a single file is built.
4. Builds as your user, then installs into a staging directory.
5. Refuses a build that would install anything but the plugin's own files
   (module, `.desktop` file, translations), anything that is not a regular
   file, and any prefix other than `/usr` or `/usr/local`.
6. Refuses to overwrite files it did not install (exit 5, or `--force`).
7. Copies exactly the listed files as root into the prefix and libdir of the
   installed `libxfce4panel-2.0` (for example `/usr/lib/x86_64-linux-gnu` on
   Debian), which is where the panel loads plugins from.
8. Records every installed file in `/var/lib/xfce4-docklike-installer/manifest.txt`.
   The record is written as "incomplete" before the first file is touched,
   so an interrupted run is detected and finished by the next one.

Running it again does nothing (unless the installed module has gone
missing, then it rebuilds); `--force` or another `--plugin-version`
rebuilds and removes the files the new build no longer installs. If your
distribution starts packaging the plugin later, the next run offers to
replace the source build by the package.

The build dependencies stay installed: the installer cannot tell which of
them you had before. It prints how to remove them.

## Trust model, in short

- Distribution repositories are trusted as your system already trusts them.
- A third-party source (AUR, MLO, PPA) is a new trust root with root-level
  power over your system. It is described before the question, never chosen
  by `--yes`, and removed again if it turns out not to provide the plugin.
  For the AUR without a helper, the PKGBUILD is shown and the package's
  files are listed before building (with `paru` or `yay`, their own review
  applies; with `--yes`, nothing is shown).
- Source builds run upstream code pinned by commit id, as your user; only
  the final copy runs as root.

Details and limits: [SECURITY.md](SECURITY.md) and [docs/DESIGN.md](docs/DESIGN.md).

## Uninstall

```bash
./install.sh --uninstall
```

It removes the `xfce4-docklike-plugin` package if one is installed (even if
you installed it yourself, not this script), or exactly the files listed in
the manifest of a source build (never a file a package owns, where the
package manager can tell), and offers to
remove the files left by version 1.x of this project, which installed the
plugin where the panel could not load it.

## Troubleshooting

- **The plugin is not in *Add New Items*.** Restart the panel:
  `xfce4-panel --restart`.
- **"pacman's package databases are not synchronised".** Run
  `sudo pacman -Syu` first. The installer never runs `pacman -Sy` alone:
  that would leave the system partially upgraded.
- **Exit status 5.** Files from another installation are in the way. Run
  `./install.sh --uninstall`, or `--force` if you know what they are.
- **"cannot ask ... without a terminal".** Run it from a terminal, or pass
  `--yes` (and `--method` if you want something else than the default).
- **"could not find out whether your repositories provide ...".** The
  package manager could not read a repository (network, mirror, proxy).
  The installer stops rather than building something your distribution may
  package: fix the repositories, or pass `--method source` on purpose.
- **On RHEL, Alma or Rocky.** Xfce comes from EPEL: `sudo dnf install epel-release`.

## Development

```bash
make lint               # ShellCheck and shfmt
make test               # bats unit tests (no root, no network)
make test-integration IMAGE=fedora:45 EXPECT=repo   # real install in a container
make test-integration IMAGE=ubuntu:24.04 EXPECT=source AS_USER=1   # same, as a user with sudo
```

See [CONTRIBUTING.md](CONTRIBUTING.md) and [docs/DESIGN.md](docs/DESIGN.md).
The audit of version 1.0.0 is in [docs/AUDIT-INITIAL.md](docs/AUDIT-INITIAL.md),
and an outside review of this version in [REVIEW.md](REVIEW.md) (both in French).

`script.sh`, the 1.x entry point, still works: it warns and runs `install.sh`.
It will be removed in 3.0.

## License

[GPL-3.0-or-later](LICENSE). The plugin itself is developed by the Xfce
project and is not part of this repository.
