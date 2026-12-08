#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Source builds: release selection, integrity check, manifest handling.
# Everything happens below BATS_TEST_TMPDIR; nothing runs as root.

setup() {
	load test_helper
	load_installer
	ROOT_CMD=()
	export TMPDIR=$BATS_TEST_TMPDIR
	STATE_DIR="$BATS_TEST_TMPDIR/state"
	ROOT="$BATS_TEST_TMPDIR/root"
	mkdir -p -- "$ROOT/usr/lib" "$ROOT/usr/share"
	WINDOWING=''
	pm_windowing_version() {
		[[ -n $WINDOWING ]] || return 1
		printf '%s\n' "$WINDOWING"
	}
}

# write_state VERSION PATH... : pretend a source build installed PATHs.
write_state() {
	local version=$1
	shift
	mkdir -p -- "$STATE_DIR"
	printf '%s\n' "$@" >"$STATE_DIR/manifest.txt"
	printf '%s\n' "version=$version" "prefix=$ROOT/usr" >"$STATE_DIR/install-info"
}

@test "the supported releases are pinned to full commit ids" {
	[ "$(source_supported_versions)" = '0.5.1 0.4.2' ]
	local entry version build commit
	for entry in "${SOURCE_RELEASES[@]}"; do
		read -r version build commit <<<"$entry"
		[[ $build == meson || $build == autotools ]]
		[[ $commit =~ ^[0-9a-f]{40}$ ]]
	done
	[ "$(source_release 0.4.2)" = '0.4.2 autotools 9debe3d943081091f5b2fa205513104896b55d88' ]
	run ! source_release 0.4.3
}

@test "0.5.1 (meson) is selected when libxfce4windowing is recent enough" {
	WINDOWING=4.20.1
	source_select_version
	[ "$SRC_VERSION" = 0.5.1 ]
	[ "$SRC_BUILD" = meson ]
	WINDOWING=4.19.4
	source_select_version
	[ "$SRC_VERSION" = 0.5.1 ]
}

@test "a provider without a version ('?') counts as recent enough" {
	WINDOWING='?'
	source_select_version
	[ "$SRC_VERSION" = 0.5.1 ]
}

@test "0.4.2 (autotools) is selected when libxfce4windowing is too old or missing" {
	WINDOWING=4.19.3
	source_select_version
	[ "$SRC_VERSION" = 0.4.2 ]
	[ "$SRC_BUILD" = autotools ]
	WINDOWING=''
	source_select_version
	[ "$SRC_VERSION" = 0.4.2 ]
}

@test "requesting 0.5.1 without a recent libxfce4windowing fails (exit 3) unless --force" {
	WINDOWING=4.19.1
	PLUGIN_VERSION=0.5.1
	run source_select_version
	[ "$status" -eq 3 ]
	[[ $output == *'--plugin-version 0.4.2'* ]]
	FORCE=1
	source_select_version
	[ "$SRC_VERSION" = 0.5.1 ]
}

@test "the fetched tag must point to the pinned commit" {
	local repo="$BATS_TEST_TMPDIR/upstream" commit
	local -a id=(-c user.name=test -c user.email=test@example.invalid)
	git init --quiet "$repo"
	git -C "$repo" "${id[@]}" commit --quiet --allow-empty -m 'release'
	git -C "$repo" "${id[@]}" tag -a -m 'annotated tag' xfce4-docklike-plugin-0.4.2
	commit=$(git -C "$repo" rev-parse HEAD)
	SOURCE_URL="file://$repo" SRC_VERSION=0.4.2

	SRC_COMMIT=$commit
	run source_fetch
	[ "$status" -eq 0 ]
	[[ $output == *"Verified xfce4-docklike-plugin-0.4.2 (commit $commit)"* ]]

	WORK_DIR='' SRC_COMMIT=0123456789abcdef0123456789abcdef01234567
	run source_fetch
	[ "$status" -eq 1 ]
	[[ $output == *'integrity check failed'* ]]
}

@test "the manifest lists files and symlinks of the stage, not directories" {
	WORK_DIR="$BATS_TEST_TMPDIR/work" STAGE_DIR="$BATS_TEST_TMPDIR/stage"
	mkdir -p -- "$WORK_DIR" "$STAGE_DIR/usr/lib/xfce4/panel/plugins" "$STAGE_DIR/usr/share/locale/fr/LC_MESSAGES"
	touch "$STAGE_DIR/usr/lib/xfce4/panel/plugins/libdocklike.so" \
		"$STAGE_DIR/usr/share/locale/fr/LC_MESSAGES/xfce4-docklike-plugin.mo"
	ln -s libdocklike.so "$STAGE_DIR/usr/lib/xfce4/panel/plugins/libdocklike.so.0"
	source_stage_manifest
	run cat "$STAGE_MANIFEST"
	[ "${lines[0]}" = /usr/lib/xfce4/panel/plugins/libdocklike.so ]
	[ "${lines[1]}" = /usr/lib/xfce4/panel/plugins/libdocklike.so.0 ]
	[ "${lines[2]}" = /usr/share/locale/fr/LC_MESSAGES/xfce4-docklike-plugin.mo ]
	[ "${#lines[@]}" -eq 3 ]
}

@test "a build without the panel module is rejected" {
	WORK_DIR="$BATS_TEST_TMPDIR/work" STAGE_DIR="$BATS_TEST_TMPDIR/stage"
	mkdir -p -- "$WORK_DIR" "$STAGE_DIR/usr/share"
	touch "$STAGE_DIR/usr/share/README"
	run source_stage_manifest
	[ "$status" -eq 1 ]
	[[ $output == *'did not produce'* ]]
}

@test "existing files not installed by this script are a conflict (exit 5)" {
	touch "$ROOT/usr/lib/owned-by-someone"
	STAGE_MANIFEST="$BATS_TEST_TMPDIR/new-manifest"
	printf '%s\n' "$ROOT/usr/lib/owned-by-someone" "$ROOT/usr/lib/new-file" >"$STAGE_MANIFEST"
	run source_check_conflicts
	[ "$status" -eq 5 ]
	[[ $output == *"$ROOT/usr/lib/owned-by-someone"* ]]
	[[ $output != *new-file* ]]
	FORCE=1
	run source_check_conflicts
	[ "$status" -eq 0 ]
	[[ $output == *'--force: overwriting'* ]]
}

@test "files from the previous source build are not conflicts" {
	touch "$ROOT/usr/lib/libdocklike.so"
	write_state 0.4.2 "$ROOT/usr/lib/libdocklike.so"
	STAGE_MANIFEST="$BATS_TEST_TMPDIR/new-manifest"
	printf '%s\n' "$ROOT/usr/lib/libdocklike.so" >"$STAGE_MANIFEST"
	source_check_conflicts
}

@test "only normalised absolute paths below the prefix may be deleted" {
	_manifest_path_is_safe /usr/lib/xfce4/panel/plugins/libdocklike.so /usr
	run ! _manifest_path_is_safe usr/lib/libdocklike.so /usr
	run ! _manifest_path_is_safe /usr/../etc/passwd /usr
	run ! _manifest_path_is_safe /usr/./lib/x /usr
	run ! _manifest_path_is_safe /usr//lib/x /usr
	run ! _manifest_path_is_safe /etc/passwd /usr
	run ! _manifest_path_is_safe /usrlocal/lib/x /usr
	run ! _manifest_path_is_safe /usr /usr
}

@test "removal refuses unexpected paths and keeps files a package now owns" {
	touch "$ROOT/usr/lib/a" "$ROOT/usr/lib/b"
	pm_owns() { [[ $1 == */b ]]; }
	run source_remove_paths "$ROOT/usr" "$ROOT/usr/lib/a" "$ROOT/usr/lib/b"
	[ "$status" -eq 0 ]
	[ ! -e "$ROOT/usr/lib/a" ]
	[ -e "$ROOT/usr/lib/b" ]
	[[ $output == *"kept $ROOT/usr/lib/b"* ]]

	run source_remove_paths "$ROOT/usr" "$ROOT/usr/lib/../../etc"
	[ "$status" -eq 1 ]
	[[ $output == *'refusing to remove'* ]]
}

@test "an upgrade removes the files the new build no longer installs" {
	touch "$ROOT/usr/lib/old" "$ROOT/usr/lib/kept"
	write_state 0.4.2 "$ROOT/usr/lib/kept" "$ROOT/usr/lib/old"
	STAGE_MANIFEST="$BATS_TEST_TMPDIR/new-manifest"
	printf '%s\n' "$ROOT/usr/lib/kept" >"$STAGE_MANIFEST"
	source_remove_stale
	[ ! -e "$ROOT/usr/lib/old" ]
	[ -e "$ROOT/usr/lib/kept" ]
}

@test "the install state records the build and can be read back" {
	WORK_DIR="$BATS_TEST_TMPDIR/work"
	mkdir -p -- "$WORK_DIR"
	STAGE_MANIFEST="$WORK_DIR/manifest.txt"
	printf '%s\n' /usr/lib/x >"$STAGE_MANIFEST"
	SRC_VERSION=0.5.1 SRC_COMMIT=1b53c5c722604fb517ee392d664782f08de11597 SRC_BUILD=meson
	INSTALL_PREFIX=/usr INSTALL_LIBDIR=/usr/lib64 SOURCE_URL='https://example.org/repo.git?x=1'
	source_save_state
	source_is_installed
	[ "$(source_state_get version)" = 0.5.1 ]
	[ "$(source_state_get libdir)" = /usr/lib64 ]
	[ "$(source_state_get source_url)" = 'https://example.org/repo.git?x=1' ]
	run ! source_state_get no_such_key
	[ "$(stat -c %a "$STATE_DIR/install-info")" = 644 ]
}

@test "uninstalling a source build removes its files and its state" {
	mkdir -p -- "$ROOT/usr/lib/xfce4/panel/plugins"
	touch "$ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so" "$ROOT/usr/share/docklike.desktop"
	write_state 0.4.2 "$ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so" "$ROOT/usr/share/docklike.desktop"
	source_uninstall
	[ ! -e "$ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so" ]
	[ ! -e "$ROOT/usr/share/docklike.desktop" ]
	[ ! -e "$STATE_DIR" ]
	run ! source_is_installed
}
