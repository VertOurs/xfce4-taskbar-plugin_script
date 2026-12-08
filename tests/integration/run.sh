#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# End-to-end test, meant to run as root inside a disposable container:
# install the plugin with install.sh, check that the module sits in the
# panel's plugin directory and that its libraries resolve, check that a
# second run detects the installation, uninstall, check that it is gone.
#
# Usage: tests/integration/run.sh EXPECTED_METHOD [install.sh options...]
#   EXPECTED_METHOD: repo (a package must end up installed), source (a
#   source build with a manifest must end up installed) or any (either; for
#   distributions whose repositories could not be checked beforehand).
#
# With AS_USER=1, the installer runs as a regular user with passwordless
# sudo, as it is meant to be used: builds run as that user and only the
# privileged steps go through sudo.

set -Eeuo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd -P)
INSTALLER="$ROOT/install.sh"
STATE_DIR=/var/lib/xfce4-docklike-installer
AS_USER=${AS_USER:-0}
TEST_USER=docklike-tester
MANIFEST_COPY=''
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

# os_ids : " ID ID_LIKE " from /etc/os-release, parsed (never sourced).
os_ids() {
	local key value id='' like=''
	while IFS="=" read -r key value || [[ -n $key ]]; do
		value=${value#[\"\']}
		value=${value%[\"\']}
		case $key in
		ID) id=$value ;;
		ID_LIKE) like=$value ;;
		esac
	done </etc/os-release
	printf ' %s %s ' "$id" "$like"
}

# Turn a minimal container into something closer to an Xfce desktop: the
# tools every desktop has, and xfce4-panel itself so that the test can check
# that the plugin lands where the panel loads plugins from.
prepare_container() {
	case "$(os_ids)" in
	*" debian "* | *" ubuntu "*)
		retry apt-get update
		DEBIAN_FRONTEND=noninteractive retry apt-get install -y --no-install-recommends xfce4-panel
		;;
	*" arch "*)
		# The installer never syncs pacman databases (no partial upgrades).
		retry pacman -Syu --noconfirm --needed xfce4-panel
		;;
	*" mageia "*)
		# The image's media point to a single mirror. When it does not
		# answer, use Mageia's mirror list instead (example given by
		# urpmi.addmedia --help).
		if ! urpmi.update -a; then
			echo 'the configured mirror failed: switching to the Mageia mirror list' >&2
			urpmi.removemedia -a
			# shellcheck disable=SC2016 # $MIRRORLIST is expanded by urpmi
			retry urpmi.addmedia --distrib --mirrorlist '$MIRRORLIST'
		fi
		retry urpmi --auto xfce4-panel
		;;
	*" fedora "*)
		retry dnf install -y xfce4-panel
		;;
	*" suse "*)
		retry zypper --non-interactive install --no-recommends gawk findutils xfce4-panel
		;;
	esac
	if ((AS_USER)); then
		add_test_user
	fi
}

# add_test_user : a regular user allowed to run anything with sudo without
# a password (what a desktop user with a cached sudo session looks like).
add_test_user() {
	command -v sudo >/dev/null 2>&1 || install_packages sudo
	useradd --create-home "$TEST_USER"
	printf '%s ALL=(ALL) NOPASSWD: ALL\n' "$TEST_USER" >"/etc/sudoers.d/$TEST_USER"
	chmod 0440 "/etc/sudoers.d/$TEST_USER"
}

install_packages() {
	case "$(os_ids)" in
	*" debian "* | *" ubuntu "*) DEBIAN_FRONTEND=noninteractive retry apt-get install -y --no-install-recommends "$@" ;;
	*" arch "*) retry pacman -S --noconfirm --needed "$@" ;;
	*" mageia "*) retry urpmi --auto "$@" ;;
	*" fedora "*) retry dnf install -y "$@" ;;
	*" suse "*) retry zypper --non-interactive install --no-recommends "$@" ;;
	esac
}

# installer ARGS... : run install.sh as root, or as the test user. sudo, not
# runuser: add_test_user guarantees sudo, while Fedora images lack runuser.
installer() {
	if ((AS_USER)); then
		sudo -u "$TEST_USER" -H -- bash "$INSTALLER" "$@"
	else
		bash "$INSTALLER" "$@"
	fi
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
	# The plugin depends on xfce4-panel, so its clock plugin must be there.
	panel_dir=$(panel_plugin_dir) || fail "xfce4-panel's own plugins not found: cannot check the module location"
	[[ $module == "$panel_dir/libdocklike.so" ]] || fail "module installed in $(dirname "$module"), panel loads from $panel_dir"
	printf 'panel plugin directory: %s (match)\n' "$panel_dir"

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
	local path
	if plugin_module >/dev/null; then
		fail "libdocklike.so still present after --uninstall"
	fi
	# Every file of the source build, not only the module.
	if [[ -s $MANIFEST_COPY ]]; then
		while IFS= read -r path; do
			[[ ! -e $path && ! -L $path ]] || fail "$path still present after --uninstall"
		done <"$MANIFEST_COPY"
	fi
	[[ ! -e /usr/share/xfce4/panel/plugins/docklike.desktop ]] || fail "docklike.desktop still present"
	[[ ! -e $STATE_DIR ]] || fail "$STATE_DIR still present"
}

step "Preparing the container"
prepare_container

as_who=root
((AS_USER)) && as_who="$TEST_USER with sudo"
step "Install as $as_who ($*)"
installer --yes "$@"

step "Checking the installation"
assert_installed
MANIFEST_COPY=$(mktemp)
[[ ! -e $STATE_DIR/manifest.txt ]] || cp -- "$STATE_DIR/manifest.txt" "$MANIFEST_COPY"

step "Second run must be a no-op"
status=0
output=$(installer --yes "$@" 2>&1) || status=$?
printf '%s\n' "$output"
((status == 0)) || fail "second run failed with exit status $status"
grep -qE 'already installed|Nothing to do' <<<"$output" || fail "second run did not detect the existing installation"

step "Uninstall"
installer --yes --uninstall

step "Checking the removal"
assert_removed

printf '\nPASS (%s)\n' "$expected"
