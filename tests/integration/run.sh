#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# End-to-end test, meant to run as root inside a disposable container:
# install the plugin with install.sh, check that the panel can load it,
# check that a second run is a no-op, uninstall, check that it is gone.
#
# Usage: tests/integration/run.sh EXPECTED_METHOD [install.sh options...]
#   EXPECTED_METHOD: repo (a package must end up installed), source (a
#   source build with a manifest must end up installed) or any (either; for
#   distributions whose repositories could not be checked beforehand).

set -Eeuo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
INSTALLER="$ROOT/install.sh"
STATE_DIR=${DOCKLIKE_STATE_DIR:-/var/lib/xfce4-docklike-installer}
expected=${1:?usage: run.sh repo|source|any [install.sh options...]}
shift
case $expected in
repo | source | any) ;;
*)
	printf 'unknown expectation: %s\n' "$expected" >&2
	exit 2
	;;
esac

step() { printf '\n### %s\n' "$*"; }
fail() {
	printf 'FAIL: %s\n' "$*" >&2
	exit 1
}

# retry CMD... : the preparation talks to distribution mirrors; a slow
# mirror should not fail a test of the installer.
retry() {
	local attempt
	for attempt in 1 2 3; do
		"$@" && return 0
		printf 'attempt %d failed: %s\n' "$attempt" "$*" >&2
		sleep $((attempt * 15))
	done
	return 1
}

# Turn a minimal container into something closer to an Xfce desktop: the
# tools every desktop has, and xfce4-panel itself so that the test can check
# that the plugin lands where the panel loads plugins from.
prepare_container() {
	# shellcheck source=/dev/null
	. /etc/os-release
	case " $ID ${ID_LIKE:-} " in
	*" debian "* | *" ubuntu "*)
		retry apt-get update
		DEBIAN_FRONTEND=noninteractive retry apt-get install -y --no-install-recommends xfce4-panel
		;;
	*" arch "*)
		# The installer never syncs pacman databases (no partial upgrades).
		retry pacman -Syu --noconfirm --needed xfce4-panel
		;;
	*" mageia "*)
		retry urpmi.update -a
		retry urpmi --auto xfce4-panel
		;;
	*" fedora "*)
		retry dnf install -y xfce4-panel
		;;
	*" suse "*)
		retry zypper --non-interactive install --no-recommends gawk findutils xfce4-panel
		;;
	esac
}

# plugin_module : print the path of libdocklike.so in the panel's plugin
# directory, wherever the distribution puts it.
plugin_module() {
	local dir
	for dir in /usr/lib /usr/lib64 /usr/lib/*-linux-gnu*; do
		if [[ -e $dir/xfce4/panel/plugins/libdocklike.so ]]; then
			printf '%s\n' "$dir/xfce4/panel/plugins/libdocklike.so"
			return 0
		fi
	done
	return 1
}

# panel_plugin_dir : the directory the installed xfce4-panel loads its own
# plugins from (it ships the clock plugin there).
panel_plugin_dir() {
	local clock
	clock=$(find /usr/lib /usr/lib64 -path '*/xfce4/panel/plugins/libclock.so' -print -quit 2>/dev/null) || true
	[[ -n $clock ]] || return 1
	dirname -- "$clock"
}

assert_installed() {
	local module panel_dir missing
	module=$(plugin_module) || fail "libdocklike.so not found in any panel plugin directory"
	printf 'module: %s\n' "$module"
	[[ -e /usr/share/xfce4/panel/plugins/docklike.desktop ]] || fail "docklike.desktop missing"

	# The module must sit next to the panel's own plugins, otherwise the
	# panel lists the plugin but cannot load it (the 1.x bug).
	if panel_dir=$(panel_plugin_dir); then
		[[ $module == "$panel_dir/libdocklike.so" ]] || fail "module installed in $(dirname "$module"), panel loads from $panel_dir"
		printf 'panel plugin directory: %s (match)\n' "$panel_dir"
	else
		printf 'panel plugin directory: xfce4-panel not installed, location check skipped\n'
	fi

	missing=$(ldd "$module" | grep 'not found' || true)
	[[ -z $missing ]] || fail "unresolved libraries: $missing"

	local actual=repo
	[[ -e $STATE_DIR/manifest.txt ]] && actual=source
	printf 'installed by: %s\n' "$actual"
	if [[ $expected != any && $expected != "$actual" ]]; then
		fail "expected a $expected install, got a $actual install"
	fi
	if [[ $actual == source ]]; then
		grep -qxF "$module" "$STATE_DIR/manifest.txt" || fail "module not listed in the manifest"
		printf 'manifest: %s files, %s\n' "$(wc -l <"$STATE_DIR/manifest.txt")" "$(grep '^version=' "$STATE_DIR/install-info")"
	fi
}

assert_removed() {
	if plugin_module >/dev/null; then
		fail "libdocklike.so still present after --uninstall"
	fi
	[[ ! -e /usr/share/xfce4/panel/plugins/docklike.desktop ]] || fail "docklike.desktop still present"
	[[ ! -e $STATE_DIR ]] || fail "$STATE_DIR still present"
}

step "Preparing the container"
prepare_container

step "Install ($*)"
bash "$INSTALLER" --yes "$@"

step "Checking the installation"
assert_installed

step "Second run must be a no-op"
output=$(bash "$INSTALLER" --yes "$@" 2>&1)
printf '%s\n' "$output"
grep -qE 'already installed|Nothing to do' <<<"$output" || fail "second run did not detect the existing installation"

step "Uninstall"
bash "$INSTALLER" --yes --uninstall

step "Checking the removal"
assert_removed

printf '\nPASS (%s)\n' "$expected"
