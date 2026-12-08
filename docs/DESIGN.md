# Design notes

How the installer is organised, and why it does things the way it does.
User documentation is in the [README](../README.md).

## Layout

```
install.sh              entry point: options, error traps, dispatch
script.sh               1.x entry point, kept as a deprecated wrapper
lib/common.sh           logging, dry-run aware execution, privileges, prompts, versions
lib/os.sh               os-release parsing and backend selection
lib/plan.sh             decision logic, install and uninstall flows
lib/source.sh           pinned releases, build, staging, manifest
lib/backends/*.sh       one file per package manager
tests/unit/*.bats       unit tests (bats), with fixtures
tests/integration/      end-to-end test run as root in a container
```

Every file under `lib/` only defines variables and functions when it is
sourced. That is what lets the unit tests source them and replace any
function.

## Detecting the distribution

`/etc/os-release` (or `/usr/lib/os-release`) is **parsed, never sourced**:
it is data, and sourcing it would run whatever it contains. A unit test
checks that `ID=$(touch file)` does not create the file.

The backend is chosen by `ID` first, then by `ID_LIKE`. The order matters:
Mageia declares `ID_LIKE="mandriva fedora"` but uses urpmi, not DNF.

| Backend | Selected for |
|---|---|
| `apt` | `debian`, `ubuntu`, anything `ID_LIKE` debian or ubuntu |
| `pacman` | `arch`, anything `ID_LIKE` arch |
| `dnf` | `fedora`, anything `ID_LIKE` fedora, rhel or centos |
| `zypper` | `opensuse*`, `sles`, `sled`, anything `ID_LIKE` suse or opensuse |
| `urpmi` | `mageia` |
| `eopkg` | `solus` |
| `moss` | `aerynos`, `serpentos` |

NixOS is recognised and refused (exit 3) with a pointer to nixpkgs: an
imperative installer has no place on a declarative system.

## Backend interface

A backend is a file that defines these functions. `tests/unit/backends.bats`
checks that every backend defines them.

| Function | Contract |
|---|---|
| `PM_LABEL` | name shown to the user |
| `pm_init` | check that the tools exist; may refuse the system (pacman without sync databases) |
| `pm_refresh` | refresh metadata, or nothing when that would be harmful or useless |
| `pm_query PKG` | print the upstream version available from the configured repositories, or fail. `?` means available, version unknown (moss) |
| `pm_installed PKG` | true when the package is installed |
| `pm_owns PATH` | true when a package owns the file (optional) |
| `pm_install PKG...`, `pm_remove PKG...` | through `run_root`, so that dry-run and logging apply |
| `pm_windowing_version` | version of `libxfce4windowing` development files available, or fail |
| `pm_panel_dev_available` | true when `libxfce4panel-2.0` development files can be installed |
| `pm_build_deps common\|meson\|autotools` | build dependencies, one per line |
| `pm_third_party` | print the id of a known third-party source for this release, or fail |
| `tp_describe`, `tp_install`, `tp_rollback`, `tp_removal_hint` | the third-party source (required when `pm_third_party` can succeed) |
| `pm_not_found_hint` | optional advice when nothing provides the plugin |
| `pm_legacy_files` | optional: files left by version 1.x (APT only, 1.x was Debian-only) |

Where the package manager resolves capabilities (DNF, zypper, urpmi, moss),
build dependencies are written `pkgconfig(name)`, exactly the names the
upstream build asks for. That avoids guessing each distribution's `-devel`
package names, which is where installers usually rot.

## Decision flow

```
installed as a package? ── yes ──> nothing to do
        │ no
installed from source? ─── yes ──> package now available? offer to switch to it
        │ no                       same release? nothing to do (--force rebuilds)
        ▼
in the configured repositories? ── yes ──> install the package
        │ no
known third-party source? ── yes ──> describe it, ask: third-party or source build
        │ no                         (--yes answers "source build")
        ▼
source build of a pinned release
```

`--method` forces one branch and fails (exit 3) when it has nothing to offer.

### Third-party sources

| Backend | Source | Offered when | Undo |
|---|---|---|---|
| APT | PPA `ppa:xubuntu-dev/extras` | Ubuntu 22.04 and 24.04 (and derivatives with `UBUNTU_CODENAME` jammy or noble) | `add-apt-repository --remove`, automatic if the PPA does not provide the plugin |
| pacman | AUR `xfce4-docklike-plugin-git` | always, but only reached when `[extra]` lacks the plugin | nothing to undo; the PKGBUILD is shown before building; refused as root |
| urpmi | MLO (`repository.mageialinux-online.org`) | Mageia 9, x86_64 and i586 (Mageia 9 is end of life since 2026-09-30, which the description says) | media added are recorded (diff of `urpmq --list-media`) and removed if MLO does not provide the plugin |

No COPR for Fedora: the plugin is in Fedora 43 and later, and a COPR would
add a trust root for releases that are end-of-life anyway.

## Source builds

### Pinned releases

`lib/source.sh` lists the releases it can build with the commit each
release tag points to:

| Release | Build system | Needs | Commit |
|---|---|---|---|
| 0.5.1 | meson | libxfce4windowing >= 4.19.4, gtk-layer-shell | `1b53c5c722604fb517ee392d664782f08de11597` |
| 0.4.2 | autotools | libwnck 3 | `9debe3d943081091f5b2fa205513104896b55d88` |

The tag is fetched with `git init` + `git fetch --depth 1 <url>
refs/tags/<tag>` + `git checkout FETCH_HEAD`, then `HEAD^{commit}` must equal
the pinned commit. A moved tag, a compromised mirror or a man in the middle
stops the installation before anything is built. Because of that check,
`--source-url` can safely point to a mirror.

**Limit:** the upstream repository uses SHA-1 object ids. A SHA-1 collision
attack on git objects is expensive but not impossible, and git's
collision-detecting SHA-1 makes the known attacks fail. A tarball with a
SHA-256 checksum would be stronger, but the Xfce release tarballs of these
versions are not all published, and the git path also works with mirrors.

0.4.2 exists because 0.4.3 and later need `libxfce4windowing` >= 4.19.4,
which Debian 12, Ubuntu 22.04/24.04 and Mageia 9 do not have. Building
0.5.1 there would mean building half of Xfce from source.

### Install location

The panel of Xfce 4.18 and 4.20 loads modules from its own libdir only. On
Debian that is `/usr/lib/<multiarch>`, on Fedora `/usr/lib64`. Version 1.x
installed into `/usr/lib/xfce4/...` on Debian, where the panel listed the
plugin but could not load it. The prefix and libdir now come from
`pkg-config --variable=prefix|libdir libxfce4panel-2.0`. The integration test
checks that the module ends up next to the panel's own `libclock.so`.

### Staging, manifest, conflicts

1. The build installs into `$WORK_DIR/stage` (`DESTDIR`), as the user.
2. Every file and symlink of the stage is listed: that is the manifest.
3. Files of the manifest that already exist and were not installed by the
   previous source build are conflicts: exit 5, unless `--force`.
4. Files of the previous build that the new one no longer installs are
   removed (upgrade).
5. The stage is copied with `tar -C / --no-same-owner --no-overwrite-dir
   --keep-directory-symlink`, archiving the top-level entries and never `.`:
   extracting `.` would apply the stage's permissions to `/`.
6. The manifest and a small `install-info` (version, commit, prefix,
   libdir, URL, date) go to `/var/lib/xfce4-docklike-installer/`.

Removal deletes only manifest entries that are absolute, normalised (no
`..`, `.`, `//`) and below the recorded prefix, and skips any file a package
now owns.

The process runs with `umask 022` so that installed files are readable by
everyone whatever the caller's umask.

## Bash conventions

- `set -Eeuo pipefail` and `shopt -s inherit_errexit`, Bash 4.4 or later.
  The version check is written in POSIX syntax so that `sh install.sh`
  fails with a message instead of a syntax error.
- `set -e` is ignored inside a function called from a condition
  (`if f`, `f || x`). Functions that are called that way (`tp_install`)
  check each step themselves; functions that must not be
  (`_handle_existing_source_build`) report through a variable
  (`INSTALL_DONE`) instead of their status.
- `pipefail` plus `grep -q` can turn a match into a failure (SIGPIPE on the
  writer): outputs are captured first, then matched.
- Every command that changes the system goes through `run_cmd`, `run_root`
  or `run_in`. In dry-run mode they print the command (shell-quoted, ready to
  paste) instead of running it, and questions take their default answer, so
  that a dry run shows the whole path.
- Package-manager output is read with `LC_ALL=C`.
- Prompts read from `/dev/tty` (`PROMPT_IN`), so that piping the script
  does not feed answers by accident; tests point them at files.

## Tests

- `make lint`: ShellCheck (with `-x`, following sourced files) and shfmt.
- `make test`: bats. No root, no network. Package managers are replaced by
  shell functions or stub executables that print recorded output
  (`tests/unit/fixtures/`, where each file's origin is documented).
- `make test-integration IMAGE=... EXPECT=repo|source|any`: the real thing,
  as root in a throwaway container. CI runs it in 13 jobs on 10 images.
