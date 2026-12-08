#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Source builds: release selection, integrity check, confinement of the
# installed files, manifest and state handling. Installed paths are
# relative to INSTALL_ROOT, a temporary directory; nothing runs as root.

setup() {
	load test_helper
	load_installer
	ROOT_CMD=()
	export TMPDIR=$BATS_TEST_TMPDIR
	STATE_DIR="$BATS_TEST_TMPDIR/state"
	INSTALL_ROOT="$BATS_TEST_TMPDIR/root"
	INSTALL_PREFIX=/usr INSTALL_LIBDIR=/usr/lib
	WORK_DIR="$BATS_TEST_TMPDIR/work" STAGE_DIR="$BATS_TEST_TMPDIR/stage"
	mkdir -p -- "$INSTALL_ROOT/usr/lib" "$INSTALL_ROOT/usr/share" "$WORK_DIR" "$STAGE_DIR"
	WINDOWING=''
	pm_windowing_version() {
		[[ -n $WINDOWING ]] || return 1
		printf '%s\n' "$WINDOWING"
	}
}

# write_state STATE VERSION PATH... : pretend a source build installed PATHs.
write_state() {
	local state=$1 version=$2
	shift 2
	mkdir -p -- "$STATE_DIR"
	printf '%s\n' "$@" >"$STATE_DIR/manifest.txt"
	printf '%s\n' "state=$state" "version=$version" prefix=/usr >"$STATE_DIR/install-info"
}

# installed PATH... : create files below INSTALL_ROOT.
installed() {
	local path
	for path in "$@"; do
		mkdir -p -- "$(dirname -- "$INSTALL_ROOT$path")"
		: >"$INSTALL_ROOT$path"
	done
}

# staged PATH... : create files in the stage.
staged() {
	local path
	for path in "$@"; do
		mkdir -p -- "$(dirname -- "$STAGE_DIR$path")"
		printf 'content of %s\n' "$path" >"$STAGE_DIR$path"
	done
}

# --- Releases ----------------------------------------------------------------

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

# --- Fetch -------------------------------------------------------------------

@test "the fetched tag must point to the pinned commit, checked before checkout" {
	local repo="$BATS_TEST_TMPDIR/upstream" commit
	local -a id=(-c user.name=test -c user.email=test@example.invalid)
	git init --quiet "$repo"
	echo code >"$repo/marker"
	git -C "$repo" add marker
	git -C "$repo" "${id[@]}" commit --quiet -m 'release'
	git -C "$repo" "${id[@]}" tag -a -m 'annotated tag' xfce4-docklike-plugin-0.4.2
	commit=$(git -C "$repo" rev-parse HEAD)
	SOURCE_URL="file://$repo" SRC_VERSION=0.4.2
	WORK_DIR=''

	SRC_COMMIT=$commit
	run source_fetch
	[ "$status" -eq 0 ]
	[[ $output == *"Verified xfce4-docklike-plugin-0.4.2 (commit $commit)"* ]]

	SRC_COMMIT=0123456789abcdef0123456789abcdef01234567
	run source_fetch
	[ "$status" -eq 1 ]
	[[ $output == *'integrity check failed'* ]]
	# Only the verified fetch has a work tree: the refused one wrote nothing.
	run find "$TMPDIR" -path '*/src/marker'
	[ "${#lines[@]}" -eq 1 ]
}

@test "without the panel's development files, the build stops before choosing a release" {
	pm_panel_dev_available() { return 1; }
	pm_not_found_hint() { echo 'enable the extra repository'; }
	# plan_resolve_method has already printed the hint once.
	_print_not_found_hint 2>/dev/null
	run source_install
	[ "$status" -eq 3 ]
	[[ $output == *'libxfce4panel-2.0'* ]]
	[[ $output != *'enable the extra repository'* ]]
	[[ $output != *'Upstream release'* ]]
}

@test "source URLs with credentials are refused (exit 2)" {
	source_url_check https://gitlab.xfce.org/panel-plugins/xfce4-docklike-plugin.git
	source_url_check file:///srv/mirror.git
	run source_url_check https://user:token@example.org/repo.git
	[ "$status" -eq 2 ]
}

# --- Install locations -------------------------------------------------------

@test "install locations come from the system's pkg-config file only" {
	stub_command pkg-config '
		[[ -n ${PKG_CONFIG_PATH:-} ]] && { echo /home/someone/.local; exit 0; }
		case $1 in
		--variable=prefix) echo /usr ;;
		--variable=libdir) echo /usr/lib/x86_64-linux-gnu ;;
		esac'
	PKG_CONFIG_PATH=/home/someone/.local/lib/pkgconfig source_detect_paths
	[ "$INSTALL_PREFIX" = /usr ]
	[ "$INSTALL_LIBDIR" = /usr/lib/x86_64-linux-gnu ]
}

@test "a panel outside /usr and /usr/local is refused (exit 3)" {
	stub_command pkg-config '
		case $1 in
		--variable=prefix) echo /opt/xfce ;;
		--variable=libdir) echo /opt/xfce/lib ;;
		esac'
	run source_detect_paths
	[ "$status" -eq 3 ]
	[[ $output == *'only install into /usr /usr/local'* ]]
}

# --- Manifest and confinement ------------------------------------------------

@test "the manifest lists the files of the stage, not directories" {
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so /usr/lib/xfce4/panel/plugins/libdocklike.la \
		/usr/share/xfce4/panel/plugins/docklike.desktop /usr/share/locale/sr@latin/LC_MESSAGES/xfce4-docklike-plugin.mo
	source_stage_manifest
	run printf '%s\n' "${STAGE_FILES[@]}"
	[ "${lines[0]}" = /usr/lib/xfce4/panel/plugins/libdocklike.la ]
	[ "${lines[1]}" = /usr/lib/xfce4/panel/plugins/libdocklike.so ]
	[ "${lines[2]}" = /usr/share/locale/sr@latin/LC_MESSAGES/xfce4-docklike-plugin.mo ]
	[ "${lines[3]}" = /usr/share/xfce4/panel/plugins/docklike.desktop ]
	[ "${#lines[@]}" -eq 4 ]
}

@test "only the plugin's own files are accepted, even under share" {
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so \
		/usr/share/polkit-1/rules.d/00-x.rules \
		/usr/share/dbus-1/system-services/x.service \
		/usr/share/locale/fr/LC_MESSAGES/other.mo \
		/usr/lib/xfce4/panel/plugins/libother.so
	run source_stage_manifest
	[ "$status" -eq 1 ]
	[[ $output == *'/usr/share/polkit-1/rules.d/00-x.rules (not a file of the plugin)'* ]]
	[[ $output == *'/usr/share/dbus-1/system-services/x.service'* ]]
	[[ $output == *'/usr/share/locale/fr/LC_MESSAGES/other.mo'* ]]
	[[ $output == *'/usr/lib/xfce4/panel/plugins/libother.so'* ]]
}

@test "symlinks and other special files in the stage are rejected" {
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so
	mkdir -p -- "$STAGE_DIR/usr/share/xfce4/panel/plugins"
	ln -s /home/someone/evil.desktop "$STAGE_DIR/usr/share/xfce4/panel/plugins/docklike.desktop"
	mkfifo -- "$STAGE_DIR/usr/lib/xfce4/panel/plugins/libdocklike.la"
	run source_stage_manifest
	[ "$status" -eq 1 ]
	[[ $output == *'docklike.desktop (not a regular file)'* ]]
	[[ $output == *'libdocklike.la (not a regular file)'* ]]
}

@test "a build without the panel module is rejected" {
	staged /usr/share/README
	run source_stage_manifest
	[ "$status" -eq 1 ]
	[[ $output == *'did not produce'* ]]
}

@test "a build that installs outside the plugin's directories is rejected" {
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so /etc/sudoers.d/zz /usr/lib/libother.so
	run source_stage_manifest
	[ "$status" -eq 1 ]
	[[ $output == *'/etc/sudoers.d/zz'* ]]
	[[ $output == *'/usr/lib/libother.so'* ]]
	[[ $output == *'refusing to install this build'* ]]
}

@test "only the files of the manifest are copied, with root-made directories" {
	umask 022
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so /usr/share/xfce4/panel/plugins/docklike.desktop
	source_stage_manifest
	# Added to the stage after the checks: must not be installed.
	staged /usr/share/added-later
	chmod 0777 "$STAGE_DIR/usr/share/xfce4"
	source_install_files
	[ -f "$INSTALL_ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so" ]
	[ -f "$INSTALL_ROOT/usr/share/xfce4/panel/plugins/docklike.desktop" ]
	[ ! -e "$INSTALL_ROOT/usr/share/added-later" ]
	[ "$(stat -c %a "$INSTALL_ROOT/usr/share/xfce4")" = 755 ]
}

@test "installed files never keep setuid bits or group and world write" {
	umask 022
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so /usr/share/xfce4/panel/plugins/docklike.desktop
	chmod 4777 "$STAGE_DIR/usr/lib/xfce4/panel/plugins/libdocklike.so"
	chmod 0666 "$STAGE_DIR/usr/share/xfce4/panel/plugins/docklike.desktop"
	source_stage_manifest
	source_install_files
	[ "$(stat -c %a "$INSTALL_ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so")" = 755 ]
	[ "$(stat -c %a "$INSTALL_ROOT/usr/share/xfce4/panel/plugins/docklike.desktop")" = 644 ]
}

@test "a staged file swapped for a symlink after the checks is caught" {
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so
	source_stage_manifest
	# A link inside the directory: some tar wrappers turn links that leave
	# the extraction directory into plain files, which would hide the check.
	mv -- "$STAGE_DIR/usr/lib/xfce4/panel/plugins/libdocklike.so" "$STAGE_DIR/usr/lib/xfce4/panel/plugins/other.so"
	ln -s other.so "$STAGE_DIR/usr/lib/xfce4/panel/plugins/libdocklike.so"
	run source_install_files
	[ "$status" -eq 1 ]
	[[ $output == *'not regular files'* ]]
}

@test "files written in the work directory after the checks change nothing" {
	staged /usr/lib/xfce4/panel/plugins/libdocklike.so
	source_stage_manifest
	# What a process left behind by the build could do: the work directory
	# belongs to the user.
	staged /etc/sudoers.d/evil
	printf '%s\n' /etc/sudoers.d/evil >>"$WORK_DIR/manifest.txt"
	source_install_files
	SRC_VERSION=0.5.1 SRC_COMMIT=1b53c5c722604fb517ee392d664782f08de11597 SRC_BUILD=meson
	source_write_state complete "${STAGE_FILES[@]}"
	[ -f "$INSTALL_ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so" ]
	[ ! -e "$INSTALL_ROOT/etc/sudoers.d/evil" ]
	run cat "$STATE_DIR/manifest.txt"
	[ "$output" = /usr/lib/xfce4/panel/plugins/libdocklike.so ]
}

# --- Conflicts and removal ---------------------------------------------------

@test "existing files not installed by this script are a conflict (exit 5)" {
	installed /usr/lib/owned-by-someone
	STAGE_FILES=(/usr/lib/owned-by-someone /usr/lib/new-file)
	source_snapshot_previous
	run source_check_conflicts
	[ "$status" -eq 5 ]
	[[ $output == *'/usr/lib/owned-by-someone'* ]]
	[[ $output != *new-file* ]]
	FORCE=1
	run source_check_conflicts
	[ "$status" -eq 0 ]
	[[ $output == *'--force: overwriting'* ]]
}

@test "files from the previous source build are not conflicts" {
	installed /usr/lib/libdocklike.so
	write_state complete 0.4.2 /usr/lib/libdocklike.so
	STAGE_FILES=(/usr/lib/libdocklike.so)
	source_snapshot_previous
	source_check_conflicts
}

@test "only normalised absolute paths below the prefix may be deleted" {
	_manifest_path_is_safe /usr/lib/xfce4/panel/plugins/libdocklike.so /usr
	run ! _manifest_path_is_safe usr/lib/libdocklike.so /usr
	run ! _manifest_path_is_safe /usr/../etc/passwd /usr
	run ! _manifest_path_is_safe /usr/./lib/x /usr
	run ! _manifest_path_is_safe /usr//lib/x /usr
	run ! _manifest_path_is_safe /usr/lib/.. /usr
	run ! _manifest_path_is_safe /etc/passwd /usr
	run ! _manifest_path_is_safe /usrlocal/lib/x /usr
	run ! _manifest_path_is_safe /usr /usr
}

@test "removal refuses unexpected paths and keeps files a package now owns" {
	installed /usr/lib/a /usr/lib/b
	pm_owns() { [[ $1 == */b ]]; }
	run source_remove_paths /usr /usr/lib/a /usr/lib/b
	[ "$status" -eq 0 ]
	[ ! -e "$INSTALL_ROOT/usr/lib/a" ]
	[ -e "$INSTALL_ROOT/usr/lib/b" ]
	[[ $output == *"kept /usr/lib/b"* ]]

	run source_remove_paths /usr /usr/lib/../../etc
	[ "$status" -eq 1 ]
	[[ $output == *'refusing to remove'* ]]
}

@test "an upgrade removes the files the new build no longer installs" {
	installed /usr/lib/old /usr/lib/kept
	write_state complete 0.4.2 /usr/lib/kept /usr/lib/old
	STAGE_FILES=(/usr/lib/kept)
	source_snapshot_previous
	source_remove_stale
	[ ! -e "$INSTALL_ROOT/usr/lib/old" ]
	[ -e "$INSTALL_ROOT/usr/lib/kept" ]
}

# --- State -------------------------------------------------------------------

@test "the install state records the build and can be read back" {
	SRC_VERSION=0.5.1 SRC_COMMIT=1b53c5c722604fb517ee392d664782f08de11597 SRC_BUILD=meson
	INSTALL_LIBDIR=/usr/lib64 SOURCE_URL='https://example.org/repo.git?x=1'
	source_write_state complete /usr/lib/x
	source_is_installed
	source_is_complete
	[ "$(source_state_get version)" = 0.5.1 ]
	[ "$(source_state_get libdir)" = /usr/lib64 ]
	[ "$(source_state_get source_url)" = 'https://example.org/repo.git?x=1' ]
	run ! source_state_get no_such_key
	[ "$(stat -c %a "$STATE_DIR/install-info")" = 644 ]
	[ "$(cat "$STATE_DIR/manifest.txt")" = /usr/lib/x ]
}

@test "an interrupted build is recorded as incomplete" {
	source_write_state incomplete /usr/lib/x
	source_is_installed
	run ! source_is_complete
}

@test "uninstalling a source build removes its files and its state" {
	installed /usr/lib/xfce4/panel/plugins/libdocklike.so /usr/share/docklike.desktop
	write_state complete 0.4.2 /usr/lib/xfce4/panel/plugins/libdocklike.so /usr/share/docklike.desktop
	source_uninstall
	[ ! -e "$INSTALL_ROOT/usr/lib/xfce4/panel/plugins/libdocklike.so" ]
	[ ! -e "$INSTALL_ROOT/usr/share/docklike.desktop" ]
	[ ! -e "$STATE_DIR" ]
	run ! source_is_installed
}

@test "uninstall refuses a state that records an unexpected prefix" {
	installed /usr/lib/a
	write_state complete 0.4.2 /etc/passwd
	sed -i 's|^prefix=.*|prefix=/etc|' "$STATE_DIR/install-info"
	run source_uninstall
	[ "$status" -eq 1 ]
	[[ $output == *"records the prefix '/etc'"* ]]
}
