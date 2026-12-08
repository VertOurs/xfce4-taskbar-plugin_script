# xfce4-docklike-installer

[![CI](https://github.com/VertOurs/xfce4-taskbar-plugin_script/actions/workflows/ci.yml/badge.svg)](https://github.com/VertOurs/xfce4-taskbar-plugin_script/actions/workflows/ci.yml)
[![Status: maintenance mode](https://img.shields.io/badge/status-maintenance%20mode-lightgrey.svg)](#project-status)
[![License: GPL v3](https://img.shields.io/badge/license-GPL--3.0--or--later-blue.svg)](LICENSE)

One command to install the Xfce panel plugin
[Docklike Taskbar](https://docs.xfce.org/panel-plugins/xfce4-docklike-plugin/start)
(`xfce4-docklike-plugin`) on most Linux distributions, the way that
distribution expects it:

1. **from your distribution's repositories** when they have it (most do in 2026);
2. otherwise **from a known third-party source** (AUR, Mageia's MLO, the
   Xubuntu PPA), only if you choose it after reading what it implies;
3. otherwise **by building a pinned upstream release**, verified by commit id,
   installed where the panel actually loads plugins, and removable cleanly.

It never builds what your package manager can provide, unless you ask for
it (`--method source`, `--plugin-version` or `--source-url`).

**Do you need it?** If your distribution packages the plugin (Debian 13,
Ubuntu 25.04 and later, Arch, Fedora, openSUSE Tumbleweed and Leap 16.0,
Mageia 10, Solus), install it with your package manager: that is all this
installer would do there. It is useful on the releases that do not package
it (Debian 12, Ubuntu 22.04 and 24.04, Linux Mint based on them, and the
end-of-life Mageia 9 and openSUSE Leap 15.6), or when you want one command
that does the right thing everywhere.

The repository keeps its historical name, `xfce4-taskbar-plugin_script`,
from version 1.x.

## Project status

**Maintenance mode.** The installer is feature-complete and passes its
automated installation tests on 10 distribution releases. It is not under
active development, because the maintainer does not use it at the moment.

What that means in practice:

- **Tested automatically, never by hand.** On every change, CI installs the
  plugin for real in fresh containers of 10 distribution releases, checks
  that the module sits in the panel's own plugin directory and that its
  libraries resolve, runs the installer a second time (it must detect the
  existing installation), uninstalls it and checks that nothing is left.
  Nobody has tried it on a real desktop installation, and for the same
  reason no such testing is planned. The table below
  says what the support of each distribution rests on.
- **The weekly CI run may be paused.** The same tests also run every week,
  to notice when a distribution changes. GitHub disables scheduled
  workflows in a public repository after 60 days without activity; they
  can be resumed from the *Actions* tab.
- **No new features are planned.** Bug reports, and fixes for distributions
  that change, are welcome and will be looked at on a best-effort basis.
- **If it stops working and nobody fixes it**, the repository will be
  archived rather than left looking maintained.

## Supported distributions

| Distribution | What the installer does | How it is verified |
|---|---|---|
| Debian 13 and later | Installs the Debian package | CI (Debian 13) |
| Debian 12 | Builds release 0.4.2 | CI |
| Ubuntu 25.04 and later | Installs the Ubuntu package | CI (Ubuntu 26.04) |
| Ubuntu 22.04 and 24.04 | Offers the PPA `xubuntu-dev/extras`, or builds 0.4.2 (default) | CI for the build (22.04 as root, 24.04 as root and as a user); PPA never run |
| Linux Mint 21 and 22 | Same as the Ubuntu release it is based on | Unit tests only (Mint 22) |
| Arch Linux and derivatives | Installs the package from `[extra]`; offers the AUR (`-git`) only if `[extra]` lacks it | CI: package, build, and AUR (forced with `--method third-party`) |
| Fedora 43 and later | Installs the Fedora package | CI (Fedora 45): package; build as root and as a user |
| RHEL rebuilds (Alma, Rocky) | Without EPEL: says to enable it and stops (exit 3). With EPEL: its package if it has one, otherwise a build | Unit tests only |
| openSUSE Tumbleweed, Slowroll | Installs the openSUSE package | CI (Tumbleweed) |
| openSUSE Leap 16.0 | Installs the openSUSE package | CI |
| openSUSE Leap 15.6 (end of life since 2026-04-30) | Installs the package from Backports if enabled, otherwise builds; upgrading to Leap 16.0 is the better fix | Unit tests only |
| Mageia 10 and later | Installs the Mageia package | CI (Mageia 10) |
| Mageia 9 (end of life since 2026-09-30) | Offers the community MLO repository, or builds 0.4.2 (default); upgrading to Mageia 10 is the better fix | Dry run only; MLO never run |
| Solus | Installs the Solus package | Unit tests only |
| aerynOS | Stops with an explanation: aerynOS ships no Xfce | Unit tests only |
| NixOS | Out of scope: use `xfce.xfce4-docklike-plugin` from nixpkgs | Unit tests only |

- **CI:** a job of [the CI matrix](.github/workflows/ci.yml) runs the whole
  cycle described above in a fresh container.
- **Dry run only:** the decision path was run against the real package
  manager, without installing.
- **Unit tests only:** the logic is tested with recorded or documented
  package-manager output. It has never run on that system.

## Quick start

Run it as your regular user, not with `sudo ./install.sh`: it asks for
`sudo` (or `doas`) itself before changing anything, and builds as you.

```bash
git clone https://github.com/VertOurs/xfce4-taskbar-plugin_script.git
cd xfce4-taskbar-plugin_script
./install.sh --dry-run   # show the plan, change nothing
./install.sh             # do it; asks before anything that matters
```

Then restart the panel (`xfce4-panel --restart`) and add "Docklike Taskbar"
from *Panel > Add New Items*.

`sudo` may ask for your password again if a long build outlives its cached
credentials. Running the installer as root also works, but then the build
runs as root too.

**Requirements:** Bash 4.4 or later and the usual base tools (`awk`, `sed`,
`grep`, `sort`, `mktemp`, GNU `tar`). A source build installs its own build
dependencies.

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
| `-y`, `--yes` | ask nothing: answer yes to yes/no questions and take the default in menus (never a third-party source); the package manager does not ask either |
| `--no-refresh` | do not refresh the package metadata first |
| `--force` | rebuild an existing source build; overwrite files this script did not install (including 1.x leftovers); try `--plugin-version 0.5.1` even when the libraries look too old |
| `--keep-work-dir` | keep the temporary build directory |
| `-v`, `--verbose` | print each command before running it |
| `-h`, `--help`, `-V`, `--version` | help, version |

`--opt=value` works as well as `--opt value`.

### Exit status

| Code | Meaning |
|---|---|
| 0 | success, or nothing to do |
| 1 | error: a command failed, an integrity check failed, a repository could not be read or refreshed |
| 2 | invalid command line |
| 3 | unsupported system, or nothing installable with the chosen method |
| 4 | aborted (by the user, or a question could not be asked without a terminal) |
| 5 | conflict: files this script did not install are in the way, or the plugin is already installed another way and must be removed first (`--uninstall`) |
| 130, 143 | interrupted (Ctrl-C) or terminated |

### Environment

| Variable | Effect |
|---|---|
| `DOCKLIKE_SOURCE_URL` | default for `--source-url`, checked the same way; unlike the option, it does not imply `--method source` |
| `TMPDIR` | where the temporary build directory is created (default `/tmp`) |
| `NO_COLOR` | disable colours |
| `DOCKLIKE_OS_RELEASE_FILE` | for tests: read this file instead of `/etc/os-release` |

Other settings are deliberately not read from the environment: a stray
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
7. Copies exactly those files as root into the prefix and libdir of the
   installed `libxfce4panel-2.0` (for example `/usr/lib/x86_64-linux-gnu` on
   Debian), which is where the panel loads plugins from. No copied file can
   be setuid or writable by other users.
8. Records every installed file in `/var/lib/xfce4-docklike-installer/manifest.txt`.
   The record is marked "incomplete" before the first file is touched, so
   an interrupted run is detected and finished by the next one.

Running it again installs nothing, unless the installed module has gone
missing (then it rebuilds). `--force` or another `--plugin-version`
rebuilds and removes the files the new build no longer installs. If your
distribution starts packaging the plugin later, the next run offers to
replace the source build with the package.

The build dependencies stay installed, since the installer cannot tell
which of them you had before. It says so at the end.

## Trust model, in short

- Distribution repositories are trusted as your system already trusts them.
- A third-party source (AUR, MLO, PPA) is a new trust root with root-level
  power over your system. It is described before the question, never chosen
  by `--yes`, and removed again if it turns out not to provide the plugin.
  For the AUR without a helper, the PKGBUILD is shown and the package's
  files are listed before building (with `paru` or `yay`, their own review
  applies; with `--yes`, nothing is shown).
- Source builds run upstream code pinned by commit id, as your user; only
  the final copy of the plugin's own files runs as root. Building as your
  user protects the system from mistakes in the build, not from a hostile
  one: see [SECURITY.md](SECURITY.md).

Details and known limits: [SECURITY.md](SECURITY.md) and
[docs/DESIGN.md](docs/DESIGN.md).

## Uninstall

```bash
./install.sh --uninstall
```

It removes the `xfce4-docklike-plugin` package if one is installed (even if
you installed it yourself, not with this script), or exactly the files
listed in the manifest of a source build. It never deletes a file that a
package owns, on the package managers that can tell (all but eopkg and
moss). It also offers to remove the files left by version 1.x of this
project, which installed the plugin where the panel could not load it.

## Troubleshooting

- **The plugin is not in *Add New Items*.** Restart the panel:
  `xfce4-panel --restart`.
- **"pacman's package databases are not synchronised".** Run
  `sudo pacman -Syu` first. The installer never runs `pacman -Sy` alone:
  that would leave the system partially upgraded.
- **Exit status 5.** Files from another installation are in the way. Run
  `./install.sh --uninstall`, or `--force` if you know what they are.
- **"cannot ask ... without a terminal".** Run it from a terminal, or pass
  `--yes` (and `--method` if you want something other than the default).
- **"could not refresh the package metadata".** A repository failed to
  update. Fix or disable it, or run again with `--no-refresh` to use the
  metadata you already have.
- **"could not find out whether your repositories provide ...".** The
  package manager could not read a repository (network, mirror, proxy).
  The installer stops rather than building something your distribution may
  package: fix the repositories, or pass `--method source` on purpose.
  Only APT, DNF and zypper report such failures; with the other package
  managers, a failed query reads as "not available".
- **On RHEL, AlmaLinux or Rocky Linux.** Xfce comes from EPEL, which also
  needs the CRB repository: follow
  [EPEL's instructions](https://docs.fedoraproject.org/en-US/epel/getting-started/)
  (on AlmaLinux 9, for example: `sudo dnf config-manager --set-enabled crb`,
  then `sudo dnf install epel-release`).

Reporting a problem: open an issue with the output of
`./install.sh --dry-run --verbose` and the content of `/etc/os-release`.

## How it is built

It follows current practice for a tool that changes the system with root
privileges:

- ShellCheck and shfmt clean, strict mode (`set -Eeuo pipefail`,
  `inherit_errexit`);
- unit tests (bats) and container integration tests, as root and as a
  regular user with `sudo`;
- upstream sources pinned by commit and verified before they are used;
- builds run as your user; only an allow-listed copy of the plugin's own
  files runs as root;
- a dry-run mode that prints every command that would change the system;
- CI with read-only permissions, actions pinned by commit, Dependabot;
- a documented trust model, design notes and a critical review, with the
  points it leaves open (see below).

## Development

```bash
make lint               # ShellCheck and shfmt
make test               # bats unit tests (no root, no network)
make test-integration IMAGE=fedora:45 EXPECT=repo                  # real install in a container
make test-integration IMAGE=ubuntu:24.04 EXPECT=source AS_USER=1   # same, as a user with sudo
```

- [CONTRIBUTING.md](CONTRIBUTING.md): how to contribute, add a distribution
  or an upstream release.
- [docs/DESIGN.md](docs/DESIGN.md): how the installer is organised and why.
- [SECURITY.md](SECURITY.md): trust model, hardening, known limits.
- [CHANGELOG.md](CHANGELOG.md): what changed in each version.
- [docs/AUDIT-INITIAL.md](docs/AUDIT-INITIAL.md) (in French): the audit of
  version 1.0.0, which no longer worked.
- [REVIEW.md](REVIEW.md) (in French): a critical self-review of version
  2.0.0, written by the AI assistant that rewrote the code and checked by
  two separate reviews that only had the code; it lists the points left
  open.
- `claude/`: the maintainer's working notes (in French).

`script.sh`, the 1.x entry point, still works: it prints a warning and runs
`install.sh` with the same options.

## License

[GPL-3.0-or-later](LICENSE). The plugin itself is developed by the
[Xfce project](https://gitlab.xfce.org/panel-plugins/xfce4-docklike-plugin)
and is not part of this repository.
