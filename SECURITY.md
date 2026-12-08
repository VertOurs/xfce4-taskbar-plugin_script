# Security policy

## Reporting a vulnerability

Please report security issues privately, through GitHub's
[private vulnerability reporting](https://github.com/VertOurs/xfce4-taskbar-plugin_script/security/advisories/new)
if it is enabled on this repository. Otherwise open an issue that only asks
for a private contact, without details.

Vulnerabilities of the plugin itself belong to the Xfce project:
<https://gitlab.xfce.org/panel-plugins/xfce4-docklike-plugin>.

Only the latest release of the installer is maintained.

## What the installer trusts, and what it does as root

The installer is a privileged tool: it installs packages and copies files
into `/usr`. This is what it relies on.

| Component | Trust | Mitigation |
|---|---|---|
| Your distribution's repositories | Already trusted by your system | None needed: the package manager verifies signatures |
| Third-party source (AUR, MLO, PPA) | **New trust root, with root power over the system** | Described before the question, never selected by `--yes`, removed again when it does not provide the plugin; the AUR PKGBUILD is shown before it is built; AUR builds are refused as root |
| Upstream git repository (or the `--source-url` mirror) | Untrusted transport | The fetched tag must resolve to the commit pinned in `lib/source.sh`, otherwise nothing is built |
| Upstream build system (meson or autotools) | Runs upstream code at the pinned commit | Runs as the calling user; meson never downloads subprojects (`--wrap-mode nodownload`); only the final copy runs as root |
| This repository | Trusted: you run it | Read `install.sh --dry-run` first; every command that changes the system is printed |

Other measures:

- `/etc/os-release` is parsed, never sourced.
- The work directory is created with `mktemp -d` (mode 0700), not a
  predictable path in `/tmp`.
- Files are installed with `umask 022`, `tar --no-same-owner
  --no-overwrite-dir`, never by extracting `.` over `/`.
- Uninstalling deletes only manifest entries that are absolute, normalised
  paths below the recorded prefix, and never a file a package owns.
- Existing files that the installer did not write are never overwritten
  without `--force`.
- CI runs with read-only token permissions and actions pinned by commit.

## Known limits

- **SHA-1.** The commit check relies on git's SHA-1 object ids. Git uses
  collision-detecting SHA-1, which defeats the known collision attacks, but
  this is weaker than a SHA-256 checksum of a release tarball.
- **The AUR package is unpinned.** `xfce4-docklike-plugin-git` builds the
  latest upstream development code, whatever it is at that moment. It is
  only reached when Arch's `[extra]` does not have the plugin, and only if
  you choose it.
- **PPA and MLO packages are not reviewed by Ubuntu or Mageia.** A PPA can
  also upgrade other packages of your system.
- **Build dependencies stay installed** after a source build, which widens
  the installed software. The installer says so and leaves the removal to
  you, since it cannot know which packages you had before.
- **Pinned commits are only as good as their review.** Adding a release
  means checking the commit against the upstream tag from two independent
  places (see CONTRIBUTING.md).
