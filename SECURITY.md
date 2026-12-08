# Security policy

## Reporting a vulnerability

Please do not describe a vulnerability in a public issue. Open an issue
that only asks for a private contact, without details, and the maintainer
will get in touch.

Vulnerabilities of the plugin itself belong to the Xfce project:
<https://gitlab.xfce.org/panel-plugins/xfce4-docklike-plugin>.

Only the latest release of the installer is maintained. The project is in
maintenance mode (see the README): reports are handled on a best-effort
basis.

## What the installer trusts, and what it does as root

The installer is a privileged tool: it installs packages and copies files
into `/usr`. This is what it relies on.

| Component | Trust | Mitigation |
|---|---|---|
| Your distribution's repositories | Already trusted by your system | None needed: the package manager verifies signatures |
| Third-party source (AUR, MLO, PPA) | **New trust root, with root power over the system** | Described before the question, never selected by `--yes` alone (only by an explicit `--method third-party`), removed again when it does not provide the plugin; without an AUR helper, the PKGBUILD is shown and the package's files listed before building; AUR builds are refused as root |
| Upstream git repository (or the `--source-url` mirror) | Untrusted transport | The fetched tag must resolve to the commit pinned in `lib/source.sh` before it is even checked out, otherwise nothing is built; URLs carrying credentials are refused so they never reach logs or the state file |
| Upstream build system (meson or autotools) | Runs upstream code at the pinned commit | Runs as the calling user; meson never downloads subprojects (`--wrap-mode nodownload`); only the final copy runs as root, and only of files the allow-list accepts (below) |
| This repository | Trusted: you run it | Read `install.sh --dry-run` first; every command that changes the system is printed |

Other measures:

- `/etc/os-release` is parsed, never sourced.
- Options are not read from the environment, so an exported variable
  cannot turn a real run into something else. Two exceptions:
  `DOCKLIKE_SOURCE_URL`, checked like `--source-url`, and
  `DOCKLIKE_OS_RELEASE_FILE` (meant for tests), which changes the backend
  chosen. Neither crosses `sudo`, which resets the environment, and both
  only affect the run of the user who sets them.
- The work directory is created with `mktemp -d` (mode 0700), not a
  predictable path in `/tmp`, and only a directory this run created is ever
  deleted.
- **Allow-list of installed files.** A source build may only install the
  plugin's own files: `libdocklike.so` (and libtool's `libdocklike.la`) in
  `<libdir>/xfce4/panel/plugins/`, `docklike.desktop` in
  `<prefix>/share/xfce4/panel/plugins/`, and
  `<prefix>/share/locale/<lang>/LC_MESSAGES/xfce4-docklike-plugin.mo`. A
  wider rule such as "anything under `/usr/share`" would let a hostile
  build add a polkit rule or a D-Bus system service, which give root. Each
  entry must also be a regular file: symlinks, fifos and devices are
  refused. The prefix must be `/usr` or `/usr/local`, read from
  `pkg-config` with `PKG_CONFIG_PATH`, `PKG_CONFIG_LIBDIR` and
  `PKG_CONFIG_SYSROOT_DIR` ignored. A build that stages anything else is
  refused before any root step.
- **No special modes.** `tar` run as root keeps the archived modes by
  default, setuid bit included. The archive is written with
  `--mode=go-w,a-st` and extracted with `--no-same-permissions` (the umask,
  022, applies), so no installed file is setuid, setgid, or writable by
  group or others, whatever the stage contains.
- Files are installed with `tar --no-same-owner --no-overwrite-dir
  --keep-directory-symlink`, copying only the entries of the manifest
  (`--no-recursion`): a missing parent directory is created 0755, never
  with the stage's permissions, and nothing is extracted over `/` itself.
  After the copy, every installed entry must be a regular file: a process
  of the user that swapped a checked file for a symlink in the stage is
  caught (the run stops and `--uninstall` removes what was copied).
- The checked file lists are kept in memory, never re-read from the work
  directory, and the state files are written by root: what the build left
  behind cannot change the list of files copied or deleted as root.
- The build runs without these variables of the caller's environment:
  `CC`, `CXX`, `CPP`, `CFLAGS`, `CPPFLAGS`, `CXXFLAGS`, `LDFLAGS`, `LIBS`,
  `PKG_CONFIG_PATH`, `PKG_CONFIG_LIBDIR`, `PKG_CONFIG_SYSROOT_DIR`,
  `LD_LIBRARY_PATH`, `LD_RUN_PATH`, `LD_PRELOAD` and `ACLOCAL_PATH`
  (`BUILD_ENV_UNSET` in `lib/source.sh`). What is installed for every user
  then does not depend on one user's settings (an rpath into a home
  directory, a private Xfce). This is about mistakes, not attacks: other
  variables still pass through.
- **Crash safety.** Before the first file is removed or copied, the state
  file records the run as incomplete, with the union of the old and new
  file lists. An interrupted run is therefore never mistaken for a finished
  one, and `--uninstall` still knows every file that may be on disk.
- Uninstalling deletes only manifest entries that are absolute, normalised
  paths below the recorded prefix, refuses a state file whose prefix is not
  `/usr` or `/usr/local`, and never deletes a file a package owns (on the
  backends that can tell: APT, pacman, DNF, zypper and urpmi; eopkg and
  moss have no such query in this installer).
- Existing files that the installer did not write are never overwritten
  without `--force`.
- CI runs with read-only token permissions and actions pinned by commit.

## Known limits

- **Building as your user is not a sandbox.** It protects the system from
  mistakes in the build, not from a hostile one. The build runs in your
  session right after `sudo` was used: a process it starts can use your
  cached `sudo` credentials (by default, for a few minutes and in the same
  terminal) or a `NOPASSWD` rule, and become root without the installer.
  It can also change a staged file between the checks and the root copy:
  a swap for a symlink is detected after the copy, not prevented. The
  protection against a hostile upstream is the pinned commit, checked when
  a release is added (see CONTRIBUTING.md).

- **SHA-1.** The commit check relies on git's SHA-1 object ids. Git uses
  collision-detecting SHA-1, which defeats the known collision attacks, but
  this is weaker than a SHA-256 checksum of a release tarball.
- **The AUR package is unpinned.** `xfce4-docklike-plugin-git` builds the
  latest upstream development code, whatever it is at that moment. It is
  only offered when Arch's `[extra]` does not have the plugin (or when you
  force it with `--method third-party`), and only used if you choose it. Listing the package's files is not a review: you still
  have to read them, and with `--yes` or an AUR helper the installer shows
  nothing itself.
- **The state directory is trusted.** `/var/lib/xfce4-docklike-installer`
  is root-owned; whoever can write there can make `--uninstall` delete
  files under `/usr` (only there, and never package-owned ones). That
  requires root already.
- **Root runs build as root.** Started as root (`sudo ./install.sh`), the
  installer warns, then builds as root. Run it as a regular user.
- **No lock against concurrent runs.** Two installers started at the same
  time can interleave; the package manager's own lock covers packages, not
  source builds.
- **PPA and MLO packages are not reviewed by Ubuntu or Mageia.** A PPA can
  also upgrade other packages of your system.
- **Build dependencies stay installed** after a source build, which widens
  the installed software. The installer says so and leaves the removal to
  you, since it cannot know which packages you had before.
- **`--force` overwrites any conflicting file**, even one that a package
  owns.
- **Replacing a source build with the package has no rollback.** Their
  files overlap, so the build is removed first, then the package
  installed. If that installation fails, the plugin is gone until a later
  run succeeds (it tries the package again; `--method source` builds
  again).
- **pacman: installing build dependencies can be a partial upgrade.** The
  installer never runs `pacman -Sy`, but if your package databases are
  newer than your installed system (after an earlier `pacman -Sy`), the
  build dependencies come from the newer databases. Run `sudo pacman -Syu`
  first.
- **APT: any failing source stops the run.** The refresh uses
  `apt-get update --error-on=any`, so one broken repository, even one that
  has nothing to do with the plugin, stops the installer. This is on
  purpose (a stale index must not be taken for "not packaged");
  `--no-refresh` skips the refresh.
- **A failed query reads as "not packaged" on pacman, urpmi, eopkg and
  moss.** Only the APT, DNF and zypper backends tell a failed query from
  a missing package.
- **The description of a third-party source goes to standard error**, the
  question to the terminal: with `./install.sh 2>log`, you would answer
  without having read it.
- **`--uninstall --yes`** passes the package manager's own "yes" option,
  which may also remove packages that depend on the plugin without asking.
  Not verified on every package manager.
- **Pinned commits are only as good as their review.** Adding a release
  means checking the commit against the upstream tag from two independent
  places (see CONTRIBUTING.md).
