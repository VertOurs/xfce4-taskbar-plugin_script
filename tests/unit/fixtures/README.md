# Test fixtures

`os-release/` holds os-release(5) files used by `tests/unit/os.bats`.

- Captured with `docker run --rm IMAGE cat /etc/os-release` on 2026-12-08:
  `debian-12`, `debian-13`, `ubuntu-22.04`, `ubuntu-24.04`, `ubuntu-26.04`,
  `arch`, `manjaro` (`manjarolinux/base`), `fedora-43`, `almalinux-9`,
  `opensuse-tumbleweed`, `opensuse-leap-15.6`, `mageia-9`, `mageia-cauldron`,
  `alpine`.
- Written by hand, reduced to the fields that matter, because no official
  container image ships the real file: `linuxmint-22` (the `linuxmintd`
  image keeps Ubuntu's file), `solus`, `aerynos`, `nixos`.
- `unquoted-crlf` is synthetic: single quotes, an empty value, upper-case
  ID and CRLF line endings, to exercise the parser.

`pm/` holds package-manager output parsed by `tests/unit/backends.bats`.

- Captured on 2026-12-08: `apt-cache-policy.available` (Ubuntu 26.04) and
  `urpmq.single` (Mageia 9).
- Written by hand after the documented formats, because the mirrors of
  these distributions were not reachable from the test machine:
  `apt-cache-policy.none`, `apt-cache-policy.epoch`, `urpmq.alternatives`,
  `pacman-si`, `zypper-search.*`, `eopkg-info.*`, `moss-search.*` (format checked against the moss source code). The
  integration tests in CI exercise the real tools for pacman and zypper;
  eopkg and moss are only covered by these fixtures.
