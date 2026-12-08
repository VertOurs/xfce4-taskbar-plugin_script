#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Decision logic: repositories first, then a third-party source chosen by
# the user, then a source build. The backend is a fake whose answers each
# test sets; actions are recorded instead of being run.

setup() {
	load test_helper
	load_installer
	ROOT_CMD=()
	STATE_DIR="$BATS_TEST_TMPDIR/state"
	CALLS="$BATS_TEST_TMPDIR/calls"
	: >"$CALLS"
	OS_PRETTY_NAME='Test OS'
	PROMPT_IN=/nonexistent/tty

	REPO_VERSION='' THIRD_PARTY='' INSTALLED=''
	pm_query() {
		[[ $1 == "$PLUGIN_PACKAGE" && -n $REPO_VERSION ]] || return 1
		printf '%s\n' "$REPO_VERSION"
	}
	pm_third_party() {
		[[ -n $THIRD_PARTY ]] || return 1
		printf '%s\n' "$THIRD_PARTY"
	}
	pm_installed() { [[ -n $INSTALLED && $1 == "$INSTALLED" ]]; }
	pm_not_found_hint() { echo 'hint from the backend'; }
	tp_describe() { echo 'description of the third-party source'; }
	pm_refresh() { echo pm_refresh >>"$CALLS"; }
	pm_install() { echo "pm_install $*" >>"$CALLS"; }
	pm_remove() { echo "pm_remove $*" >>"$CALLS"; }
	tp_install() { echo tp_install >>"$CALLS"; }
	source_install() { echo source_install >>"$CALLS"; }
	setup_privileges() { :; }
}

@test "the repository package is used when it is available" {
	REPO_VERSION=0.5.1 THIRD_PARTY=aur
	plan_resolve_method
	[ "$PLAN_METHOD" = repo ]
}

@test "a third-party source is never chosen by --yes: the source build is the default" {
	THIRD_PARTY=aur ASSUME_YES=1
	plan_resolve_method
	[ "$PLAN_METHOD" = source ]
}

@test "the user can choose the third-party source or the source build" {
	THIRD_PARTY=mlo
	prompt_answers 1
	plan_resolve_method
	[ "$PLAN_METHOD" = third-party ]
	grep -q 'From the third-party source described above' "$PROMPT_OUT"
	prompt_answers 2
	plan_resolve_method
	[ "$PLAN_METHOD" = source ]
}

@test "the third-party source is described before the question" {
	THIRD_PARTY=mlo ASSUME_YES=1
	run plan_resolve_method
	[[ $output == *'description of the third-party source'* ]]
}

@test "--method third-party skips the question" {
	THIRD_PARTY=ppa METHOD=third-party
	plan_resolve_method
	[ "$PLAN_METHOD" = third-party ]
}

@test "--method source builds even when the repositories have the plugin" {
	REPO_VERSION=0.5.1 THIRD_PARTY=aur METHOD=source
	plan_resolve_method
	[ "$PLAN_METHOD" = source ]
}

@test "without repository package nor third-party source, the plugin is built" {
	plan_resolve_method
	[ "$PLAN_METHOD" = source ]
}

@test "--method repo fails (exit 3) when the repositories lack the plugin" {
	METHOD=repo
	run plan_resolve_method
	[ "$status" -eq 3 ]
	[[ $output == *'hint from the backend'* ]]
}

@test "--method third-party fails (exit 3) when there is no known third-party source" {
	METHOD=third-party
	run plan_resolve_method
	[ "$status" -eq 3 ]
	[[ $output == *'no known third-party source'* ]]
}

@test "an installed package means there is nothing to do" {
	INSTALLED=xfce4-docklike-plugin REPO_VERSION=0.5.1
	run do_install
	[ "$status" -eq 0 ]
	[[ $output == *'already installed by your package manager'* ]]
	[ ! -s "$CALLS" ]
}

@test "an installed AUR package is not said to follow system upgrades" {
	plugin_installed_package() { INSTALLED_PACKAGE=xfce4-docklike-plugin-git; }
	run do_install
	[ "$status" -eq 0 ]
	[[ $output == *'System upgrades do not update it'* ]]
	[[ $output != *'updated with the rest of the system'* ]]
}

@test "a failed metadata refresh stops before anything is installed" {
	REPO_VERSION=0.5.1
	pm_refresh() { return 1; }
	run do_install
	[ "$status" -eq 1 ]
	[[ $output == *'could not refresh the package metadata'* ]]
	[ ! -s "$CALLS" ]
}

@test "--method source refuses to build over an installed package (exit 5)" {
	INSTALLED=xfce4-docklike-plugin METHOD=source
	run do_install
	[ "$status" -eq 5 ]
}

@test "do_install installs the repository package" {
	REPO_VERSION=0.5.1
	do_install 2>/dev/null
	grep -qx 'pm_install xfce4-docklike-plugin' "$CALLS"
}

@test "--no-refresh skips the metadata refresh" {
	REPO_VERSION=0.5.1 NO_REFRESH=1
	do_install 2>/dev/null
	run ! grep -q pm_refresh "$CALLS"
}

@test "a failed third-party install offers the source build instead" {
	THIRD_PARTY=aur METHOD=third-party ASSUME_YES=1
	tp_install() {
		echo tp_install >>"$CALLS"
		return 1
	}
	do_install 2>/dev/null
	run cat "$CALLS"
	[ "${lines[1]}" = tp_install ]
	[ "${lines[2]}" = source_install ]
}

@test "an existing source build of the same release is left alone" {
	mkdir -p -- "$STATE_DIR" "$BATS_TEST_TMPDIR/root/usr/lib/xfce4/panel/plugins"
	INSTALL_ROOT="$BATS_TEST_TMPDIR/root"
	echo /usr/lib/xfce4/panel/plugins/libdocklike.so >"$STATE_DIR/manifest.txt"
	: >"$INSTALL_ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so"
	printf '%s\n' version=0.4.2 prefix=/usr >"$STATE_DIR/install-info"
	run do_install
	[ "$status" -eq 0 ]
	[[ $output == *'0.4.2 is already installed from source'* ]]
	run ! grep -q -e pm_install -e source_install "$CALLS"
}

@test "a recorded source build whose module is gone is built again" {
	mkdir -p -- "$STATE_DIR"
	INSTALL_ROOT="$BATS_TEST_TMPDIR/root"
	echo /usr/lib/xfce4/panel/plugins/libdocklike.so >"$STATE_DIR/manifest.txt"
	printf '%s\n' version=0.4.2 prefix=/usr >"$STATE_DIR/install-info"
	run do_install
	[ "$status" -eq 0 ]
	[[ $output == *'no longer on disk: building again'* ]]
	grep -qx source_install "$CALLS"
}

@test "a failed repository query stops the installer instead of building (exit 1)" {
	pm_query() { return 2; }
	run do_install
	[ "$status" -eq 1 ]
	[[ $output == *'could not find out whether your repositories provide'* ]]
	run ! grep -q -e pm_install -e source_install "$CALLS"
}

@test "an existing source build is replaced by the package once the repositories have it" {
	mkdir -p -- "$STATE_DIR"
	: >"$STATE_DIR/manifest.txt"
	printf '%s\n' version=0.4.2 prefix=/usr >"$STATE_DIR/install-info"
	REPO_VERSION=0.5.1 ASSUME_YES=1
	do_install 2>/dev/null
	grep -qx 'pm_install xfce4-docklike-plugin' "$CALLS"
	[ ! -e "$STATE_DIR" ]
}

@test "--method repo refuses to install over a source build (exit 5)" {
	mkdir -p -- "$STATE_DIR"
	: >"$STATE_DIR/manifest.txt"
	printf '%s\n' version=0.4.2 prefix=/usr >"$STATE_DIR/install-info"
	REPO_VERSION=0.5.1 METHOD=repo
	run do_install
	[ "$status" -eq 5 ]
}

@test "--force with a 'no' to the package rebuilds from source, never installs the package" {
	mkdir -p -- "$STATE_DIR"
	: >"$STATE_DIR/manifest.txt"
	printf '%s\n' state=complete version=0.4.2 prefix=/usr >"$STATE_DIR/install-info"
	REPO_VERSION=0.5.1 FORCE=1
	prompt_answers n
	do_install 2>/dev/null
	grep -qx source_install "$CALLS"
	run ! grep -q pm_install "$CALLS"
}

@test "an interrupted source build is built again" {
	mkdir -p -- "$STATE_DIR"
	: >"$STATE_DIR/manifest.txt"
	printf '%s\n' state=incomplete version=0.5.1 prefix=/usr >"$STATE_DIR/install-info"
	REPO_VERSION=0.5.1
	run do_install
	[ "$status" -eq 0 ]
	[[ $output == *'was interrupted: building again'* ]]
	grep -qx source_install "$CALLS"
	run ! grep -q pm_install "$CALLS"
}

@test "uninstall with nothing installed says so" {
	run do_uninstall
	[ "$status" -eq 0 ]
	[[ $output == *'Nothing to remove'* ]]
}

@test "uninstall removes the installed package" {
	INSTALLED=xfce4-docklike-plugin
	do_uninstall 2>/dev/null
	grep -qx 'pm_remove xfce4-docklike-plugin' "$CALLS"
}
