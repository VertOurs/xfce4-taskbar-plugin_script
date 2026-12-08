# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Backend for Arch Linux and derivatives (pacman, plus the AUR as a
# third-party source). The backend interface is described in docs/DESIGN.md.

# shellcheck disable=SC2034 # read by install.sh
PM_LABEL='pacman'

# The AUR package "xfce4-docklike-plugin" was deleted once the plugin moved
# to [extra]; the remaining AUR package tracks the upstream development branch.
readonly AUR_PACKAGE='xfce4-docklike-plugin-git'
readonly AUR_GIT_URL="https://aur.archlinux.org/${AUR_PACKAGE}.git"
PLUGIN_PACKAGES+=("$AUR_PACKAGE")

pm_init() {
	require_commands pacman
	local dbs=(/var/lib/pacman/sync/*.db)
	if [[ ! -e ${dbs[0]} ]]; then
		die "$EXIT_UNSUPPORTED" "pacman's package databases are not synchronised. Run 'sudo pacman -Syu' first."
	fi
}

# Refreshing the databases without upgrading ('pacman -Sy') creates a
# partial upgrade, which Arch does not support. The user keeps control of
# 'pacman -Syu'; this script only reads the existing databases.
pm_refresh() {
	log_debug "pacman: databases are not refreshed on purpose (no partial upgrades)"
}

pm_query() {
	local out version
	out=$(LC_ALL=C pacman -Si "$1" 2>/dev/null) || return 1
	version=$(awk -F': ' '/^Version/ { print $2; exit }' <<<"$out")
	[[ -n $version ]] || return 1
	version_normalize "$version"
}

# pm_installed PKG : true when the package named PKG itself is installed.
# "pacman -Q NAME" also succeeds for a name an installed package only
# provides (xfce4-docklike-plugin-git provides xfce4-docklike-plugin), while
# "pacman -R" needs the real name: compare the name pacman prints.
pm_installed() {
	local name
	name=$(pacman -Qq -- "$1" 2>/dev/null) || return 1
	[[ $name == "$1" ]]
}

pm_owns() {
	pacman -Qo "$1" >/dev/null 2>&1
}

pm_install() {
	local -a flags=(--needed)
	((ASSUME_YES)) && flags+=(--noconfirm)
	run_root pacman -S "${flags[@]}" "$@"
}

pm_remove() {
	local -a flags=() packages=()
	local p
	((ASSUME_YES)) && flags+=(--noconfirm)
	for p in "$@"; do
		packages+=("$p")
		# makepkg also installs the "-debug" split package when debug
		# packages are enabled, as they are by default on Arch.
		if pm_installed "$p-debug"; then
			packages+=("$p-debug")
		fi
	done
	run_root pacman -R "${flags[@]}" "${packages[@]}"
}

pm_windowing_version() {
	pm_query libxfce4windowing
}

pm_panel_dev_available() {
	pm_query xfce4-panel >/dev/null
}

pm_build_deps() {
	case $1 in
	common)
		printf '%s\n' base-devel git gettext pkgconf tar glib2 glib2-devel gtk3 cairo libx11 \
			xfce4-panel libxfce4ui libxfce4util
		;;
	meson)
		printf '%s\n' meson ninja libxfce4windowing libxi gtk-layer-shell
		;;
	autotools)
		printf '%s\n' xfce4-dev-tools intltool autoconf automake libtool libwnck3
		;;
	esac
}

# ---------------------------------------------------------------------------
# Third-party source: the AUR.
# ---------------------------------------------------------------------------

pm_third_party() {
	echo aur
}

tp_describe() {
	cat <<EOF
The AUR (Arch User Repository) provides "${AUR_PACKAGE}". AUR packages are
user-submitted build scripts (PKGBUILD) that are not reviewed by Arch Linux:
read the PKGBUILD before building it. This "-git" package builds the latest
upstream development code, not a release. Without an AUR helper, this
script shows the PKGBUILD and the repository's files before building
(not with --yes); with paru or yay, their own review step applies.
EOF
}

# Called from a condition: every step checks its own status.
tp_install() {
	if ((EUID == 0)); then
		log_error "AUR packages cannot be built as root (makepkg refuses to). Re-run as a regular user."
		return 1
	fi
	local helper
	for helper in paru yay; do
		if command -v "$helper" >/dev/null 2>&1; then
			log_info "Using the AUR helper '$helper'."
			local -a flags=(--needed)
			((ASSUME_YES)) && flags+=(--noconfirm)
			run_cmd "$helper" -S "${flags[@]}" "$AUR_PACKAGE"
			return
		fi
	done

	log_info "No AUR helper found: building with makepkg."
	pm_install base-devel git || return 1
	make_work_dir
	local dir="$WORK_DIR/aur"
	run_cmd git clone --depth 1 "$AUR_GIT_URL" "$dir" || return 1
	if ((!DRY_RUN && !ASSUME_YES)); then
		# cat -v and %q: escape sequences in the PKGBUILD or in file names
		# must not be able to hide lines from the reader.
		log_info "PKGBUILD to be built ($dir/PKGBUILD):"
		cat -v -- "$dir/PKGBUILD" >&2 || return 1
		# Install scriptlets run as root and patches change the code: they
		# deserve a look as much as the PKGBUILD.
		log_info "Files in the AUR repository (review them in $dir before answering):"
		(cd -- "$dir" && find . -path ./.git -prune -o -type f -print0) | xargs -0 -r printf '    %q\n' >&2
		confirm "Build and install this package?" n || die "$EXIT_ABORTED" "aborted by user"
	fi
	local -a makepkg_flags=(--syncdeps --install --needed --clean)
	((ASSUME_YES)) && makepkg_flags+=(--noconfirm)
	run_in "$dir" makepkg "${makepkg_flags[@]}"
}

tp_rollback() {
	: # Nothing to undo: using the AUR does not add a repository.
}

tp_removal_hint() {
	:
}
