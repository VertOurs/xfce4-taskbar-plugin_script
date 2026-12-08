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
STATE_DIR=${DOCKLIKE_STATE_DIR:-/var/lib/xfce4-docklike-installer}
PLUGIN_VERSION=''
FORCE=0

# Filled while building.
SRC_VERSION='' SRC_BUILD='' SRC_COMMIT=''
SRC_DIR='' BUILD_DIR='' STAGE_DIR='' STAGE_MANIFEST=''
INSTALL_PREFIX='' INSTALL_LIBDIR=''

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

# source_fetch : shallow clone of the release tag, then integrity check.
source_fetch() {
	local tag="xfce4-docklike-plugin-$SRC_VERSION" head
	make_work_dir
	SRC_DIR="$WORK_DIR/src"
	log_info "Fetching $tag from $SOURCE_URL"
	# init + fetch of the tag ref rather than 'clone --branch': same shallow
	# download, without git's warning about annotated tags.
	run_cmd git -c init.defaultBranch=build init --quiet "$SRC_DIR"
	run_cmd git -C "$SRC_DIR" fetch --quiet --depth 1 --no-tags -- "$SOURCE_URL" "refs/tags/$tag"
	run_cmd git -C "$SRC_DIR" -c advice.detachedHead=false checkout --quiet FETCH_HEAD
	if ((DRY_RUN)); then
		return 0
	fi
	head=$(git -C "$SRC_DIR" rev-parse 'HEAD^{commit}')
	if [[ $head != "$SRC_COMMIT" ]]; then
		die "integrity check failed: $tag is commit $head, expected $SRC_COMMIT. Nothing was built."
	fi
	log_info "Verified $tag (commit $SRC_COMMIT)."
}

# source_detect_paths : install where the panel looks for plugins. The
# panel of Xfce 4.18 only loads modules from its own libdir, which is
# multiarch on Debian (/usr/lib/x86_64-linux-gnu) and lib64 on Fedora.
source_detect_paths() {
	if INSTALL_PREFIX=$(pkg-config --variable=prefix libxfce4panel-2.0 2>/dev/null) \
		&& INSTALL_LIBDIR=$(pkg-config --variable=libdir libxfce4panel-2.0 2>/dev/null) \
		&& [[ -n $INSTALL_PREFIX && -n $INSTALL_LIBDIR ]]; then
		:
	elif ((DRY_RUN)); then
		INSTALL_PREFIX='<prefix of libxfce4panel-2.0>'
		INSTALL_LIBDIR='<libdir of libxfce4panel-2.0>'
		return 0
	else
		die "pkg-config does not know libxfce4panel-2.0: the Xfce panel development files are missing"
	fi
	if [[ $INSTALL_LIBDIR != "$INSTALL_PREFIX"/* ]]; then
		die "unexpected layout: libdir $INSTALL_LIBDIR is outside prefix $INSTALL_PREFIX"
	fi
	log_info "Install locations (from libxfce4panel-2.0): prefix $INSTALL_PREFIX, libdir $INSTALL_LIBDIR"
}

source_build() {
	local jobs
	jobs=$(nproc 2>/dev/null) || jobs=2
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
		run_in "$SRC_DIR" env NOCONFIGURE=1 ./autogen.sh
		run_in "$SRC_DIR" ./configure --prefix="$INSTALL_PREFIX" --libdir="$INSTALL_LIBDIR"
		run_cmd make -C "$SRC_DIR" -j "$jobs"
		run_cmd make -C "$SRC_DIR" install DESTDIR="$STAGE_DIR"
		;;
	*)
		die "unknown build system '$SRC_BUILD'"
		;;
	esac
}

# source_stage_manifest : list every file the build installed in the stage.
source_stage_manifest() {
	STAGE_MANIFEST="$WORK_DIR/manifest.txt"
	if ((DRY_RUN)); then
		return 0
	fi
	(cd -- "$STAGE_DIR" && find . \( -type f -o -type l \) -print) \
		| sed 's|^\.||' | LC_ALL=C sort >"$STAGE_MANIFEST"
	if ! grep -q '/xfce4/panel/plugins/libdocklike\.so$' "$STAGE_MANIFEST"; then
		die "the build did not produce xfce4/panel/plugins/libdocklike.so"
	fi
}

source_is_installed() {
	[[ -r "$STATE_DIR/manifest.txt" && -r "$STATE_DIR/install-info" ]]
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

# source_check_conflicts : refuse to overwrite files that this script did
# not install (a distribution package, or a 1.x installation).
source_check_conflicts() {
	local path previous="$STATE_DIR/manifest.txt"
	local -a conflicts=()
	if ((DRY_RUN)); then
		return 0
	fi
	while IFS= read -r path; do
		[[ -e $path || -L $path ]] || continue
		if [[ -r $previous ]] && grep -qxF -- "$path" "$previous"; then
			continue
		fi
		conflicts+=("$path")
	done <"$STAGE_MANIFEST"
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
		[[ -e $path || -L $path ]] && remove+=("$path")
	done
	if ((${#remove[@]})); then
		run_root rm -f -- "${remove[@]}"
	fi
}

# source_remove_stale : on upgrade, delete files of the previous build that
# the new build no longer installs.
source_remove_stale() {
	local previous="$STATE_DIR/manifest.txt" prefix
	local -a stale=()
	if ((DRY_RUN)) || [[ ! -r $previous ]]; then
		return 0
	fi
	prefix=$(source_state_get prefix) || return 0
	mapfile -t stale < <(LC_ALL=C comm -23 <(LC_ALL=C sort "$previous") "$STAGE_MANIFEST")
	if ((${#stale[@]})); then
		log_info "Removing ${#stale[@]} file(s) from the previous build"
		source_remove_paths "$prefix" "${stale[@]}"
	fi
}

# source_install_files : copy the stage into / as root.
source_install_files() {
	local -a entries=() tar_extract=(tar -C / --no-same-owner --no-overwrite-dir --keep-directory-symlink -xf -)
	if ((DRY_RUN)); then
		_print_dry_run "tar -C $(quote_cmd "$STAGE_DIR") -cf - <top-level entries> | $(quote_cmd "${ROOT_CMD[@]}" "${tar_extract[@]}")"
		return 0
	fi
	# Archive the top-level entries only, never ".": extracting "." would
	# apply the stage's permissions to "/". --no-overwrite-dir keeps the
	# metadata of existing directories, --keep-directory-symlink keeps
	# symlinked directories such as /usr/lib64 -> lib.
	mapfile -t entries < <(cd -- "$STAGE_DIR" && find . -mindepth 1 -maxdepth 1 | sed 's|^\./||')
	((${#entries[@]})) || die "nothing to install"
	log_info "Installing files"
	tar -C "$STAGE_DIR" -cf - -- "${entries[@]}" | "${ROOT_CMD[@]}" "${tar_extract[@]}"
}

source_save_state() {
	local info="$WORK_DIR/install-info"
	if ((!DRY_RUN)); then
		printf '%s\n' \
			"version=$SRC_VERSION" \
			"commit=$SRC_COMMIT" \
			"build_system=$SRC_BUILD" \
			"prefix=$INSTALL_PREFIX" \
			"libdir=$INSTALL_LIBDIR" \
			"source_url=$SOURCE_URL" \
			"installed_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
			"installer_version=$INSTALLER_VERSION" >"$info"
	fi
	run_root install -d -m 0755 "$STATE_DIR"
	run_root install -m 0644 "$STAGE_MANIFEST" "$STATE_DIR/manifest.txt"
	run_root install -m 0644 "$info" "$STATE_DIR/install-info"
}

# source_install : full source path, from version selection to manifest.
source_install() {
	local -a deps=()
	source_select_version
	if ! pm_panel_dev_available; then
		if declare -F pm_not_found_hint >/dev/null; then
			pm_not_found_hint >&2
		fi
		die "$EXIT_UNSUPPORTED" "the Xfce panel development files (libxfce4panel-2.0) are not available from your repositories"
	fi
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
		require_commands git tar find comm pkg-config
	fi
	source_fetch
	source_detect_paths
	source_build
	source_stage_manifest
	source_check_conflicts
	source_remove_stale
	source_install_files
	source_save_state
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
	version=$(source_state_get version) || version='unknown'
	mapfile -t files <"$STATE_DIR/manifest.txt"
	log_info "Removing the source build of $PLUGIN_PACKAGE $version (${#files[@]} files)"
	source_remove_paths "$prefix" "${files[@]}"
	run_root rm -f -- "$STATE_DIR/manifest.txt" "$STATE_DIR/install-info"
	run_root rmdir -- "$STATE_DIR" || log_warn "$STATE_DIR is not empty, left in place"
}
