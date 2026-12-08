# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Building a pinned upstream release from source, installing it through a
# staging directory, and keeping a manifest so that it can be removed.

readonly DEFAULT_SOURCE_URL='https://gitlab.xfce.org/panel-plugins/xfce4-docklike-plugin.git'

# Upstream releases this script can build: version, build system, and the
# commit the tag "xfce4-docklike-plugin-<version>" points to. The commit is
# checked after cloning: the code that gets built is the reviewed release,
# even if the tag were moved or the clone came from a mirror.
readonly -a SOURCE_RELEASES=(
	'0.5.1 meson 1b53c5c722604fb517ee392d664782f08de11597'
	'0.4.2 autotools 9debe3d943081091f5b2fa205513104896b55d88'
)
# 0.4.3 and later need libxfce4windowing >= 4.19.4 (libwnck before that).
# Debian 12, Ubuntu 22.04/24.04 and Mageia 9 have no such version, so they
# get 0.4.2, the last release built on libwnck.
readonly SOURCE_MODERN_VERSION='0.5.1'
readonly SOURCE_LEGACY_VERSION='0.4.2'
readonly WINDOWING_MIN_VERSION='4.19.4'

SOURCE_URL=${DOCKLIKE_SOURCE_URL:-$DEFAULT_SOURCE_URL}
# Where the manifest of a source build is kept. Not configurable: a
# manifest decides what root deletes.
STATE_DIR=/var/lib/xfce4-docklike-installer
PLUGIN_VERSION=''
FORCE=0

# Prefixes a source build may install into.
readonly -a ALLOWED_PREFIXES=(/usr /usr/local)
# Directory prepended to installed paths: empty for the real system; the
# tests use a temporary directory.
INSTALL_ROOT=""

# Filled while building.
SRC_VERSION='' SRC_BUILD='' SRC_COMMIT=''
SRC_DIR='' BUILD_DIR='' STAGE_DIR=''
INSTALL_PREFIX='' INSTALL_LIBDIR=''
# The previous build, if any: its manifest (copied before anything
# changes) and its prefix.
# The checked file lists live in memory, never in files of the work
# directory: it belongs to the user, and so to anything the build left
# running, which could change a file between its check and its use as root.
STAGE_FILES=() PREVIOUS_FILES=()
PREVIOUS_PREFIX=''

source_supported_versions() {
	local entry out=()
	for entry in "${SOURCE_RELEASES[@]}"; do
		out+=("${entry%% *}")
	done
	printf '%s\n' "${out[*]}"
}

# source_release VERSION : print "version build-system commit".
source_release() {
	local entry
	for entry in "${SOURCE_RELEASES[@]}"; do
		if [[ ${entry%% *} == "$1" ]]; then
			printf '%s\n' "$entry"
			return 0
		fi
	done
	return 1
}

# source_select_version : choose the release to build and set SRC_*.
source_select_version() {
	local version=$PLUGIN_VERSION windowing entry reason modern_ok=0
	# pm_windowing_version prints "?" when the library is available but the
	# package manager does not report versions (moss).
	if windowing=$(pm_windowing_version); then
		if [[ $windowing == '?' ]] || version_ge "$windowing" "$WINDOWING_MIN_VERSION"; then
			modern_ok=1
			reason="libxfce4windowing ${windowing/#\?/(version unknown)} is available"
		else
			reason="libxfce4windowing $windowing is older than $WINDOWING_MIN_VERSION"
		fi
	else
		reason="libxfce4windowing is not available"
	fi

	if [[ -z $version ]]; then
		if ((modern_ok)); then
			version=$SOURCE_MODERN_VERSION
		else
			version=$SOURCE_LEGACY_VERSION
		fi
		log_info "Upstream release $version selected: $reason."
	fi

	entry=$(source_release "$version") \
		|| die "$EXIT_USAGE" "cannot build version '$version' (supported: $(source_supported_versions))"
	read -r SRC_VERSION SRC_BUILD SRC_COMMIT <<<"$entry"

	if [[ $SRC_VERSION != "$SOURCE_LEGACY_VERSION" ]] && ((!modern_ok && !FORCE)); then
		die "$EXIT_UNSUPPORTED" "release $SRC_VERSION needs libxfce4windowing >= $WINDOWING_MIN_VERSION ($reason); use --plugin-version $SOURCE_LEGACY_VERSION"
	fi
}

# source_url_check URL : refuse URLs carrying credentials: they would be
# printed and stored in the world-readable install-info.
source_url_check() {
	if [[ $1 =~ ^[A-Za-z][A-Za-z0-9+.-]*://[^/]*@ ]]; then
		die "$EXIT_USAGE" "the source URL must not contain credentials"
	fi
}

# source_fetch : shallow fetch of the release tag, integrity check, then
# checkout.
source_fetch() {
	local tag="xfce4-docklike-plugin-$SRC_VERSION" fetched
	source_url_check "$SOURCE_URL"
	make_work_dir
	SRC_DIR="$WORK_DIR/src"
	log_info "Fetching $tag from $SOURCE_URL"
	# Never wait for a password: a mirror that asks for one is a wrong URL.
	export GIT_TERMINAL_PROMPT=0
	# init + fetch of the tag ref rather than 'clone --branch': same shallow
	# download, without git's warning about annotated tags.
	run_cmd git -c init.defaultBranch=build init --quiet "$SRC_DIR"
	run_cmd git -C "$SRC_DIR" fetch --quiet --depth 1 --no-tags -- "$SOURCE_URL" "refs/tags/$tag"
	if ((!DRY_RUN)); then
		# Checked before the checkout, so that no unverified file is
		# written in the work tree.
		fetched=$(git -C "$SRC_DIR" rev-parse 'FETCH_HEAD^{commit}')
		if [[ $fetched != "$SRC_COMMIT" ]]; then
			die "integrity check failed: $tag is commit $fetched, expected $SRC_COMMIT. Nothing was built."
		fi
		log_info "Verified $tag (commit $SRC_COMMIT)."
	fi
	run_cmd git -C "$SRC_DIR" -c advice.detachedHead=false checkout --quiet FETCH_HEAD
}

# _prefix_is_allowed PREFIX
_prefix_is_allowed() {
	local p
	for p in "${ALLOWED_PREFIXES[@]}"; do
		[[ $1 == "$p" ]] && return 0
	done
	return 1
}

# source_detect_paths : install where the panel looks for plugins. The
# panel of Xfce 4.18 only loads modules from its own libdir, which is
# multiarch on Debian (/usr/lib/x86_64-linux-gnu) and lib64 on Fedora.
source_detect_paths() {
	# The system's .pc file, not one a PKG_CONFIG_* variable points to: root
	# installs into whatever this returns.
	local -a pkgconfig=(env -u PKG_CONFIG_PATH -u PKG_CONFIG_LIBDIR -u PKG_CONFIG_SYSROOT_DIR pkg-config)
	if INSTALL_PREFIX=$("${pkgconfig[@]}" --variable=prefix libxfce4panel-2.0 2>/dev/null) \
		&& INSTALL_LIBDIR=$("${pkgconfig[@]}" --variable=libdir libxfce4panel-2.0 2>/dev/null) \
		&& [[ -n $INSTALL_PREFIX && -n $INSTALL_LIBDIR ]]; then
		:
	elif ((DRY_RUN)); then
		INSTALL_PREFIX='<prefix of libxfce4panel-2.0>'
		INSTALL_LIBDIR='<libdir of libxfce4panel-2.0>'
		return 0
	else
		die "pkg-config does not know libxfce4panel-2.0: the Xfce panel development files are missing"
	fi
	if ! _prefix_is_allowed "$INSTALL_PREFIX"; then
		die "$EXIT_UNSUPPORTED" "libxfce4panel-2.0 is installed in $INSTALL_PREFIX; source builds only install into ${ALLOWED_PREFIXES[*]}"
	fi
	if [[ $INSTALL_LIBDIR != "$INSTALL_PREFIX"/* ]] || ! _manifest_path_is_safe "$INSTALL_LIBDIR" "$INSTALL_PREFIX"; then
		die "unexpected layout: libdir $INSTALL_LIBDIR is outside prefix $INSTALL_PREFIX"
	fi
	log_info "Install locations (from libxfce4panel-2.0): prefix $INSTALL_PREFIX, libdir $INSTALL_LIBDIR"
}

# Variables that would make the build depend on the caller's environment
# (a private Xfce in ~/.local, an rpath into a home directory, a preloaded
# library) while its result is installed for every user.
readonly -a BUILD_ENV_UNSET=(PKG_CONFIG_PATH PKG_CONFIG_LIBDIR PKG_CONFIG_SYSROOT_DIR
	CC CXX CPP CFLAGS CPPFLAGS CXXFLAGS LDFLAGS LIBS LD_LIBRARY_PATH LD_RUN_PATH LD_PRELOAD
	ACLOCAL_PATH)

source_build() {
	local jobs
	jobs=$(nproc 2>/dev/null) || jobs=2
	# The build is the last step that runs tools of the caller's choosing.
	unset "${BUILD_ENV_UNSET[@]}"
	if ((EUID == 0)); then
		log_warn "running as root: the build runs as root too. Run this script as a regular user to build without privileges."
	fi
	BUILD_DIR="$WORK_DIR/build"
	STAGE_DIR="$WORK_DIR/stage"
	log_info "Building $PLUGIN_PACKAGE $SRC_VERSION ($SRC_BUILD)"
	case $SRC_BUILD in
	meson)
		# --wrap-mode=nodownload: never fetch subprojects from the network.
		run_cmd meson setup "$BUILD_DIR" "$SRC_DIR" --prefix "$INSTALL_PREFIX" --libdir "$INSTALL_LIBDIR" \
			--buildtype release --wrap-mode nodownload
		run_cmd meson compile -C "$BUILD_DIR"
		run_cmd env DESTDIR="$STAGE_DIR" meson install -C "$BUILD_DIR" --no-rebuild
		;;
	autotools)
		# Through sh: works when the work directory is on a noexec mount.
		run_in "$SRC_DIR" env NOCONFIGURE=1 sh ./autogen.sh
		run_in "$SRC_DIR" sh ./configure --prefix="$INSTALL_PREFIX" --libdir="$INSTALL_LIBDIR"
		run_cmd make -C "$SRC_DIR" -j "$jobs"
		run_cmd make -C "$SRC_DIR" install DESTDIR="$STAGE_DIR"
		;;
	*)
		die "unknown build system '$SRC_BUILD'"
		;;
	esac
}

# _install_path_allowed PATH : a source build installs exactly the files of
# the plugin: its module (and libtool's .la), its .desktop file and its
# translations. Anything else under /usr, even under /usr/share, can give
# root to whoever wrote it (polkit rules, D-Bus system services...).
_install_path_allowed() {
	local path=$1 locale
	[[ $path != *[[:cntrl:]]* ]] || return 1
	_manifest_path_is_safe "$path" "$INSTALL_PREFIX" || return 1
	case $path in
	"$INSTALL_LIBDIR/xfce4/panel/plugins/libdocklike.so" | \
		"$INSTALL_LIBDIR/xfce4/panel/plugins/libdocklike.la" | \
		"$INSTALL_PREFIX/share/xfce4/panel/plugins/docklike.desktop")
		return 0
		;;
	esac
	locale=${path#"$INSTALL_PREFIX/share/locale/"}
	[[ $locale != "$path" && $locale =~ ^[A-Za-z0-9_.@-]+/LC_MESSAGES/xfce4-docklike-plugin\.mo$ ]]
}

# source_stage_manifest : list every file the build installed in the stage,
# and check that each one goes where the plugin belongs.
source_stage_manifest() {
	local path listing
	local -a refused=()
	STAGE_FILES=()
	if ((DRY_RUN)); then
		return 0
	fi
	# Every entry but directories: symlinks, fifos or devices are listed so
	# that they are refused below, not silently skipped.
	listing=$(cd -- "$STAGE_DIR" && find . ! -type d -print | sed 's|^\.||' | LC_ALL=C sort)
	if [[ -n $listing ]]; then
		mapfile -t STAGE_FILES <<<"$listing"
	fi
	if ! _in_list "$INSTALL_LIBDIR/xfce4/panel/plugins/libdocklike.so" "${STAGE_FILES[@]}"; then
		die "the build did not produce $INSTALL_LIBDIR/xfce4/panel/plugins/libdocklike.so"
	fi
	for path in "${STAGE_FILES[@]}"; do
		if ! _install_path_allowed "$path"; then
			refused+=("$(printf '%q' "$path") (not a file of the plugin)")
		elif [[ ! -f $STAGE_DIR$path || -L $STAGE_DIR$path ]]; then
			refused+=("$(printf '%q' "$path") (not a regular file)")
		fi
	done
	if ((${#refused[@]})); then
		log_error "the build installs files this script does not expect:"
		printf '    %s\n' "${refused[@]}" >&2
		die "refusing to install this build"
	fi
}

# _in_list NEEDLE ITEM... : true when NEEDLE is one of the ITEMs.
_in_list() {
	local needle=$1 item
	shift
	for item in "$@"; do
		if [[ $item == "$needle" ]]; then
			return 0
		fi
	done
	return 1
}

source_is_installed() {
	[[ -r "$STATE_DIR/manifest.txt" && -r "$STATE_DIR/install-info" ]]
}

# source_module_present : true when the module of the recorded source build
# is still on disk. A package installed over it and removed since takes the
# files with it, and the manifest alone would claim they are there.
source_module_present() {
	local module
	module=$(grep -m 1 -- '/xfce4/panel/plugins/libdocklike\.so$' "$STATE_DIR/manifest.txt") || return 1
	[[ -f $INSTALL_ROOT$module ]]
}

# source_state_get KEY : read a value from the install-info file.
source_state_get() {
	local key=$1 line
	[[ -r "$STATE_DIR/install-info" ]] || return 1
	while IFS= read -r line; do
		if [[ $line == "$key="* ]]; then
			printf '%s\n' "${line#*=}"
			return 0
		fi
	done <"$STATE_DIR/install-info"
	return 1
}

# source_snapshot_previous : remember the previous build (if any) before
# anything changes: its manifest and its prefix.
source_snapshot_previous() {
	local listing
	PREVIOUS_FILES=() PREVIOUS_PREFIX=''
	if ((DRY_RUN)); then
		return 0
	fi
	if [[ -r $STATE_DIR/manifest.txt ]]; then
		listing=$(LC_ALL=C sort -u -- "$STATE_DIR/manifest.txt")
		if [[ -n $listing ]]; then
			mapfile -t PREVIOUS_FILES <<<"$listing"
		fi
		PREVIOUS_PREFIX=$(source_state_get prefix) || PREVIOUS_PREFIX=''
	fi
}

# source_check_conflicts : refuse to overwrite files that this script did
# not install (a distribution package, or a 1.x installation).
source_check_conflicts() {
	local path
	local -a conflicts=()
	if ((DRY_RUN)); then
		return 0
	fi
	for path in "${STAGE_FILES[@]}"; do
		[[ -e $INSTALL_ROOT$path || -L $INSTALL_ROOT$path ]] || continue
		if _in_list "$path" "${PREVIOUS_FILES[@]}"; then
			continue
		fi
		conflicts+=("$path")
	done
	if ((${#conflicts[@]} == 0)); then
		return 0
	fi
	log_warn "these files already exist and were not installed by this script:"
	printf '    %s\n' "${conflicts[@]}" >&2
	if ((FORCE)); then
		log_warn "--force: overwriting them."
		return 0
	fi
	die "$EXIT_CONFLICT" "refusing to overwrite them. Run with --uninstall first, or use --force."
}

# _manifest_path_is_safe PATH PREFIX : only absolute, normalised paths
# below the recorded prefix are ever deleted.
_manifest_path_is_safe() {
	local path=$1 prefix=$2
	[[ $path == /* && $path != *'/../'* && $path != *'/./'* && $path != *'//'* ]] || return 1
	[[ $path != */.. && $path != */. ]] || return 1
	[[ $path == "$prefix"/* ]]
}

# source_remove_paths PREFIX PATH... : delete files, except those a package
# now owns (for instance after installing the distribution package).
source_remove_paths() {
	local prefix=$1 path
	shift
	local -a remove=()
	for path in "$@"; do
		_manifest_path_is_safe "$path" "$prefix" || die "refusing to remove unexpected path '$path'"
		if declare -F pm_owns >/dev/null && pm_owns "$path"; then
			log_warn "kept $path: it now belongs to a package"
			continue
		fi
		[[ -e $INSTALL_ROOT$path || -L $INSTALL_ROOT$path ]] && remove+=("$INSTALL_ROOT$path")
	done
	if ((${#remove[@]})); then
		run_root rm -f -- "${remove[@]}"
	fi
}

# source_remove_stale : on upgrade, delete files of the previous build that
# the new build no longer installs.
source_remove_stale() {
	local path
	local -a stale=()
	if ((DRY_RUN || ${#PREVIOUS_FILES[@]} == 0)) || [[ -z $PREVIOUS_PREFIX ]]; then
		return 0
	fi
	for path in "${PREVIOUS_FILES[@]}"; do
		_in_list "$path" "${STAGE_FILES[@]}" || stale+=("$path")
	done
	if ((${#stale[@]})); then
		log_info "Removing ${#stale[@]} file(s) from the previous build"
		source_remove_paths "$PREVIOUS_PREFIX" "${stale[@]}"
	fi
}

# source_install_files : copy the files of the manifest, and nothing else,
# from the stage to the system, as root.
source_install_files() {
	local path
	local -a wrong=()
	# shellcheck disable=SC2054 # the comma belongs to the value of --mode
	local -a archive=(tar -C "$STAGE_DIR" --no-recursion --verbatim-files-from --mode=go-w,a-st -cf - -T -)
	local -a extract=(tar -C "${INSTALL_ROOT:-/}" --no-same-owner --no-same-permissions --no-overwrite-dir
		--keep-directory-symlink -xf -)
	if ((DRY_RUN)); then
		_print_dry_run "<checked file list> | $(quote_cmd "${archive[@]}") | $(quote_cmd "${ROOT_CMD[@]}" "${extract[@]}")"
		return 0
	fi
	# Only the checked paths of the manifest are archived, never a directory
	# and never ".": whatever else appears in the user-writable stage is not
	# copied, and the directories that are missing are created by root with
	# the umask (0755), not with the stage's modes. File modes lose the
	# setuid, setgid and sticky bits and group or world write twice: when
	# archived (--mode) and when extracted (--no-same-permissions, which
	# applies the umask; tar run as root keeps the archived modes otherwise).
	# --no-overwrite-dir keeps the metadata of existing directories,
	# --keep-directory-symlink keeps symlinked directories such as
	# /usr/lib64 -> lib.
	log_info "Installing files"
	printf '%s\n' "${STAGE_FILES[@]#/}" | "${archive[@]}" | "${ROOT_CMD[@]}" "${extract[@]}"

	# The stage belongs to the user: a process of theirs could swap a checked
	# file for a symlink before tar reads it. Check what was installed.
	for path in "${STAGE_FILES[@]}"; do
		[[ -f $INSTALL_ROOT$path && ! -L $INSTALL_ROOT$path ]] || wrong+=("$(printf '%q' "$path")")
	done
	if ((${#wrong[@]})); then
		die "these installed entries are not regular files, the stage was changed during the copy: ${wrong[*]}. Remove them with --uninstall."
	fi
}

# _root_write FILE : write standard input to FILE as root, mode 0644. The
# content comes from this process, never from a file of the work directory.
_root_write() {
	local file=$1
	if ((DRY_RUN)); then
		cat >/dev/null
	fi
	run_root tee -- "$file" >/dev/null
	run_root chmod 0644 -- "$file"
}

# source_write_state STATE FILE... : record the build. STATE is
# "incomplete" while files are being changed, with the files of both
# builds, so that an interrupted run can still be uninstalled or rebuilt;
# then "complete" with the files of the new build.
source_write_state() {
	local state=$1
	shift
	run_root install -d -m 0755 "$STATE_DIR"
	if (($#)); then
		printf '%s\n' "$@"
	fi | _root_write "$STATE_DIR/manifest.txt"
	printf '%s\n' \
		"state=$state" \
		"version=$SRC_VERSION" \
		"commit=$SRC_COMMIT" \
		"build_system=$SRC_BUILD" \
		"prefix=$INSTALL_PREFIX" \
		"libdir=$INSTALL_LIBDIR" \
		"source_url=$SOURCE_URL" \
		"installed_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
		"installer_version=$INSTALLER_VERSION" | _root_write "$STATE_DIR/install-info"
}

# source_is_complete : false when the last source build was interrupted.
source_is_complete() {
	local state
	state=$(source_state_get state) || state=complete
	[[ $state == complete ]]
}

# source_install : full source path, from version selection to manifest.
source_install() {
	local pending
	local -a deps=() pending_files=()
	# Before choosing a release: without the panel there is nothing to build.
	if ! pm_panel_dev_available; then
		_print_not_found_hint
		die "$EXIT_UNSUPPORTED" "the Xfce panel development files (libxfce4panel-2.0) are not available from your repositories"
	fi
	source_select_version
	# Files from a 1.x installation would conflict with the new build: say so
	# before spending minutes on dependencies and compilation.
	if [[ -n $(_legacy_files) ]] && ((!FORCE)); then
		die "$EXIT_CONFLICT" "remove the files of the 1.x installation first: $0 --uninstall"
	fi
	mapfile -t deps < <(pm_build_deps common && pm_build_deps "$SRC_BUILD")

	log_info "Plan: build release $SRC_VERSION ($SRC_BUILD) at commit ${SRC_COMMIT:0:12} from $SOURCE_URL"
	log_info "Build dependencies: ${deps[*]}"
	confirm "Install these build dependencies and build $PLUGIN_PACKAGE $SRC_VERSION?" y \
		|| die "$EXIT_ABORTED" "aborted by user"

	pm_install "${deps[@]}"
	if ((!DRY_RUN)); then
		require_commands git tar find pkg-config
	fi
	source_fetch
	source_detect_paths
	source_build
	source_stage_manifest
	source_snapshot_previous
	source_check_conflicts
	if ((!DRY_RUN)) && [[ -n $PREVIOUS_PREFIX && $PREVIOUS_PREFIX != "$INSTALL_PREFIX" ]]; then
		die "the previous build used the prefix $PREVIOUS_PREFIX, this one $INSTALL_PREFIX: run --uninstall first"
	fi
	if ((!DRY_RUN)); then
		pending=$(printf '%s\n' "${PREVIOUS_FILES[@]}" "${STAGE_FILES[@]}" | LC_ALL=C sort -u)
		mapfile -t pending_files <<<"$pending"
	fi
	source_write_state incomplete "${pending_files[@]}"
	source_remove_stale
	source_install_files
	source_write_state complete "${STAGE_FILES[@]}"
	if ((!DRY_RUN)); then
		log_info "Installed $PLUGIN_PACKAGE $SRC_VERSION (module in $INSTALL_LIBDIR/xfce4/panel/plugins)."
		log_info "The build dependencies stay installed; remove them with your package manager if you no longer need them."
	fi
}

# source_uninstall : remove the files listed in the manifest.
source_uninstall() {
	local prefix version
	local -a files=()
	prefix=$(source_state_get prefix) || die "$STATE_DIR/install-info has no prefix: refusing to guess what to delete"
	_prefix_is_allowed "$prefix" || die "$STATE_DIR/install-info records the prefix '$prefix': refusing to delete files there"
	version=$(source_state_get version) || version='unknown'
	mapfile -t files <"$STATE_DIR/manifest.txt"
	log_info "Removing the source build of $PLUGIN_PACKAGE $version (${#files[@]} files)"
	source_remove_paths "$prefix" "${files[@]}"
	run_root rm -f -- "$STATE_DIR/manifest.txt" "$STATE_DIR/install-info"
	run_root rmdir --ignore-fail-on-non-empty -- "$STATE_DIR"
}
