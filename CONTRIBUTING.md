# Contributing

The project is in maintenance mode (see the README): it passes its
automated tests and is not under active development. Bug reports, fixes, and updates for distributions
that change are welcome and are reviewed on a best-effort basis. New
features are unlikely to be accepted unless they are small and come with
tests. Please keep changes small and focused.

## Requirements

- Bash 4.4 or later
- [ShellCheck](https://www.shellcheck.net/) 0.9 or later and
  [shfmt](https://github.com/mvdan/sh) 3.8 or later
- [bats-core](https://github.com/bats-core/bats-core) 1.5 or later
- Docker or Podman, for the integration tests

On Ubuntu 24.04, as in CI: `sudo apt-get install shellcheck shfmt bats`.

## Before opening a pull request

```bash
make lint    # ShellCheck and shfmt (formatting settings are in .editorconfig)
make test    # unit tests, no root and no network needed
```

If the change touches a backend or the source build, also run the
integration test of an affected distribution:

```bash
make test-integration IMAGE=archlinux:latest EXPECT=repo
make test-integration IMAGE=ubuntu:24.04 EXPECT=source
make test-integration IMAGE=fedora:45 EXPECT=source ARGS="--method source"
make test-integration IMAGE=ubuntu:24.04 EXPECT=source AS_USER=1
```

`AS_USER=1` runs the installer as a regular user with passwordless `sudo`,
which is how people use it; root runs miss bugs such as a build directory
the user cannot write to. Use it when the change touches privileges, the
work directory or the AUR.

CI runs all of these on every pull request and every push to `main`, and
weekly, since distribution repositories change under the installer (GitHub
pauses that weekly run after 60 days without activity in the repository).

## Conventions

- Read [docs/DESIGN.md](docs/DESIGN.md) first: it explains the backend
  interface and the Bash pitfalls the code is written around.
- Every command that changes the system goes through `run_cmd`, `run_root`
  or `run_in`, so that `--dry-run` shows it.
- Never source data files; read package-manager output with `LC_ALL=C`.
- New behaviour comes with a unit test. Recorded command output goes to
  `tests/unit/fixtures/`, and `tests/unit/fixtures/README.md` says where it
  comes from.
- User-facing messages: plain English, say what happened and what to do.
- Commit messages: a short subject in the imperative mood, optionally with
  a prefix such as `fix:`, `docs:`, `test:` or `ci:`; the body says why.

## Adding a distribution

1. Add a fixture of its `/etc/os-release` and a case in `tests/unit/os.bats`.
2. If it uses a package manager that has no backend, add
   `lib/backends/<name>.sh` implementing the interface of docs/DESIGN.md, and
   map it in `os_detect_backend` (`lib/os.sh`).
3. Add parser tests with recorded output in `tests/unit/backends.bats`.
4. If a container image exists, add it to the matrix in
   `.github/workflows/ci.yml`.
5. Update the support table of the README.

## Adding an upstream release

1. Find the commit the tag `xfce4-docklike-plugin-<version>` points to, from
   two independent places, for example:
   `git ls-remote https://gitlab.xfce.org/panel-plugins/xfce4-docklike-plugin.git 'refs/tags/xfce4-docklike-plugin-<version>^{}'`
   and the same on `https://github.com/xfce-mirror/xfce4-docklike-plugin.git`.
2. Read the upstream changes since the previous pinned release
   (`NEWS`, build files, new dependencies).
3. Add the line to `SOURCE_RELEASES` in `lib/source.sh`, update
   `SOURCE_MODERN_VERSION` or the build dependencies if needed, and the
   tests that list the releases.
4. Run the integration tests of a distribution that builds it.
