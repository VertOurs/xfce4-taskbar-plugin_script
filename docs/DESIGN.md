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
tests/integration/      end-to-end test in a container, as root or as a user with sudo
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
| `pm_query PKG` | print the upstream version available from the configured repositories. Exit 1: not available; exit 2: the query failed (unreadable repository), which stops the installer instead of falling back to a source build. Only the APT, DNF and zypper backends can tell the two apart; the others return 1 on any failure. `?` means available, version unknown (moss) |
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
| pacman | AUR `xfce4-docklike-plugin-git` | in auto mode, only when `[extra]` lacks the plugin; always with `--method third-party` | nothing to undo; without a helper and without `--yes`, the PKGBUILD is shown and the package's files listed before building; refused as root |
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
refs/tags/<tag>`; `FETCH_HEAD^{commit}` must equal the pinned commit
**before** `git checkout FETCH_HEAD`, so no unverified file ever reaches the
work tree. A moved tag, a compromised mirror or a man in the middle stops
the installation before anything is built. Because of that check,
`--source-url` can safely point to a mirror; a URL with credentials
(`https://user:token@host/...`) is refused, since it would end up in logs
and in the state file.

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

1. The prefix and libdir come from `pkg-config` run with `PKG_CONFIG_PATH`,
   `PKG_CONFIG_LIBDIR` and `PKG_CONFIG_SYSROOT_DIR` removed from its
   environment, so the caller's environment cannot redirect them. The
   prefix must be `/usr` or `/usr/local` (exit 3 otherwise).
2. The build installs into `$WORK_DIR/stage` (`DESTDIR`), as the user,
   with the compiler, linker and `pkg-config` variables of the caller's
   environment removed (`BUILD_ENV_UNSET`).
3. Every entry of the stage but directories is listed: that is the
   manifest. It is kept in memory, never in a file of the work directory,
   which the user (and anything the build left running) can change. Each path must pass the **allow-list**: absolute, normalised,
   no control character, and one of the plugin's own files
   (`<libdir>/xfce4/panel/plugins/libdocklike.{so,la}`,
   `<prefix>/share/xfce4/panel/plugins/docklike.desktop`,
   `<prefix>/share/locale/<lang>/LC_MESSAGES/xfce4-docklike-plugin.mo`).
   Each entry must be a regular file. One wrong entry and the build is
   refused: the installer cannot be made to copy a file into `/usr/bin`,
   a polkit rule into `/usr/share/polkit-1`, or a symlink anywhere. This
   guards the root copy, not the rest of the system: a hostile build still
   runs as you, with whatever your session allows (see SECURITY.md).
4. Files of the manifest that already exist and were not installed by the
   previous source build are conflicts: exit 5, unless `--force`.
5. The state file is written by root, from memory, with
   `state=incomplete` and the union of the previous and new manifests,
   before anything on disk changes.
6. Files of the previous build that the new one no longer installs are
   removed (upgrade).
7. Exactly the manifest entries are copied: `tar --no-recursion
   --verbatim-files-from --mode=go-w,a-st -T -` on the stage side,
   `tar -C / --no-same-owner --no-same-permissions --no-overwrite-dir
   --keep-directory-symlink` as root. Directories are never archived, so a
   missing one is created by root with the umask (0755), not with the
   stage's mode, and `/` itself is never extracted. No installed file can
   be setuid or writable by others. Every installed entry is then checked
   to be a regular file, in case the stage changed during the copy.
8. The state file is rewritten with `state=complete` and the new manifest.

State lives in `/var/lib/xfce4-docklike-installer/` (`manifest.txt`, and
`install-info`: state, version, commit, prefix, libdir, URL, date). A run
that finds `state=incomplete` rebuilds when a source build is the plan, and
stops (exit 5) before switching to a package, because the files on disk are
in an unknown mix. A complete record whose module is no longer on disk (a
package installed over it, then removed) is rebuilt as well.

Removal deletes only manifest entries that are absolute, normalised (no
`..`, `.`, `//`, no trailing `/.` or `/..`) and below the recorded prefix,
refuses a recorded prefix other than `/usr` or `/usr/local`, and skips any
file a package now owns. Tests run all of this against a temporary
`INSTALL_ROOT` instead of `/`.

The process runs with `umask 022` so that installed files are readable by
everyone whatever the caller's umask.

## Bash conventions

- `set -Eeuo pipefail` and `shopt -s inherit_errexit`, Bash 4.4 or later.
  The version check is written in POSIX syntax so that `sh install.sh`
  fails with a message instead of a syntax error.
- `set -e` is ignored inside a function called from a condition
  (`if f`, `f || x`). Functions that are called that way (`tp_install`)
  check each step themselves; functions that must not be
  (`_handle_existing_source_build`) report through variables
  (`INSTALL_DONE`, `REBUILD_SOURCE`) instead of their status.
- `pipefail` plus `grep -q` can turn a match into a failure (SIGPIPE on the
  writer): outputs are captured first, then matched.
- Every command that changes the system goes through `run_cmd`, `run_root`
  or `run_in`. In dry-run mode they print the command (shell-quoted, ready to
  paste) instead of running it, and questions take their default answer, so
  that a dry run shows the whole path. Two exceptions, both explicit: the
  `tar | tar` pipeline of the install step (a pipeline cannot go through
  `run_cmd`; it checks `DRY_RUN` itself and prints the pipeline), and the
  removal of the work directory, which only touches a directory this run
  created (`WORK_DIR_CREATED`).
- `run_cmd` is not called `run`: bats defines `run`, and the tests source
  the library.
- Options are set by `install.sh` only, never read from the environment
  (`DOCKLIKE_SOURCE_URL` and the test-only `DOCKLIKE_OS_RELEASE_FILE`
  aside), so that an exported `DRY_RUN=0` cannot surprise anyone.
- Package-manager output is read with `LC_ALL=C`.
- Prompts read from `/dev/tty` (`PROMPT_IN`), so that piping the script
  does not feed answers by accident; tests point them at files.

## Tests

- `make lint`: ShellCheck (with `-x`, following sourced files) and shfmt.
- `make test`: bats. No root, no network. Package managers are replaced by
  shell functions or stub executables that print recorded output
  (`tests/unit/fixtures/`, where each file's origin is documented).
- `make test-integration IMAGE=... EXPECT=repo|source|any [AS_USER=1]`: the
  real thing in a throwaway container, as root, or with `AS_USER=1` as a
  regular user with passwordless `sudo` (how the installer is meant to be
  used). CI runs it in 16 jobs on 10 images, 3 of them as a user.
