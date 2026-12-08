# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Backend for Debian, Ubuntu and their derivatives (APT).
# The backend interface is described in docs/DESIGN.md.

# shellcheck disable=SC2034 # read by install.sh
PM_LABEL='APT'

# Ubuntu releases for which the Xubuntu developers' PPA publishes the plugin
# while the Ubuntu archive does not (checked on Launchpad, 2026-12).
readonly APT_PPA='ppa:xubuntu-dev/extras'
readonly -a APT_PPA_SERIES=(jammy noble)

# Files written by version 1.x of this project (autotools build with
# --prefix=/usr and no --libdir), so that --uninstall can clean them up.
readonly -a APT_LEGACY_FILES=(
	/usr/lib/xfce4/panel/plugins/libdocklike.so
	/usr/lib/xfce4/panel/plugins/libdocklike.la
	/usr/share/xfce4/panel/plugins/docklike.desktop
)

pm_init() {
	require_commands apt-get apt-cache dpkg-query
}

pm_refresh() {
	# Without --error-on=any (APT 2.1.16 and later), apt-get update exits 0
	# when a repository cannot be fetched, and the plugin would look absent.
	run_root apt-get update --error-on=any
}

# pm_query PACKAGE : print the candidate (installable) upstream version.
pm_query() {
	local out candidate
	out=$(LC_ALL=C apt-cache policy "$1" 2>/dev/null) || return 2
	candidate=$(awk '$1 == "Candidate:" { print $2; exit }' <<<"$out")
	[[ -n $candidate && $candidate != '(none)' ]] || return 1
	version_normalize "$candidate"
}

pm_installed() {
	local status
	status=$(dpkg-query -W -f='${db:Status-Status}' "$1" 2>/dev/null) || return 1
	[[ $status == installed ]]
}

pm_owns() {
	dpkg-query -S "$1" >/dev/null 2>&1
}

_apt_get() {
	if ((ASSUME_YES)); then
		run_root env DEBIAN_FRONTEND=noninteractive apt-get -y "$@"
	else
		run_root apt-get "$@"
	fi
}

pm_install() {
	_apt_get install "$@"
}

pm_remove() {
	_apt_get remove "$@"
}

pm_windowing_version() {
	pm_query libxfce4windowing-0-dev
}

pm_panel_dev_available() {
	pm_query libxfce4panel-2.0-dev >/dev/null
}

# pm_build_deps common|meson|autotools : one package per line.
pm_build_deps() {
	case $1 in
	common)
		printf '%s\n' build-essential pkg-config git ca-certificates gettext tar \
			libglib2.0-dev libgtk-3-dev libcairo2-dev libx11-dev \
			libxfce4panel-2.0-dev libxfce4ui-2-dev libxfce4util-dev
		;;
	meson)
		printf '%s\n' meson ninja-build libxfce4windowing-0-dev libxi-dev libgtk-layer-shell-dev
		;;
	autotools)
		# intltool, autoconf, automake and libtool are only Recommends of
		# xfce4-dev-tools: list them so the build also works when
		# APT::Install-Recommends is disabled.
		printf '%s\n' xfce4-dev-tools intltool autoconf automake libtool libwnck-3-dev
		;;
	esac
}

# ---------------------------------------------------------------------------
# Third-party source: the Xubuntu developers' "extras" PPA.
# ---------------------------------------------------------------------------

pm_third_party() {
	local series=${OS_UBUNTU_CODENAME:-}
	[[ -z $series && $OS_ID == ubuntu ]] && series=$OS_VERSION_CODENAME
	local s
	for s in "${APT_PPA_SERIES[@]}"; do
		if [[ $series == "$s" ]]; then
			echo ppa
			return 0
		fi
	done
	return 1
}

tp_describe() {
	cat <<EOF
The plugin is published for Ubuntu ${OS_UBUNTU_CODENAME:-$OS_VERSION_CODENAME} in the Xubuntu developers'
"extras" PPA (${APT_PPA}). A PPA is not part of the Ubuntu archive:
its packages are not reviewed by Ubuntu, and it may upgrade other Xfce
libraries on this system (the plugin needs libxfce4windowing >= 4.19.4).
EOF
}

# Called from a condition: every step checks its own status.
tp_install() {
	if ! command -v add-apt-repository >/dev/null 2>&1; then
		pm_install software-properties-common || return 1
	fi
	# --no-update: pm_refresh below updates once, and reports its failure.
	if ! run_root add-apt-repository -y --no-update "$APT_PPA"; then
		tp_rollback
		return 1
	fi
	if ! pm_refresh; then
		tp_rollback
		return 1
	fi
	if ((!DRY_RUN)) && ! pm_query "$PLUGIN_PACKAGE" >/dev/null; then
		log_warn "$APT_PPA does not provide $PLUGIN_PACKAGE for this release."
		tp_rollback
		return 1
	fi
	if ! pm_install "$PLUGIN_PACKAGE"; then
		tp_rollback
		return 1
	fi
}

tp_rollback() {
	log_info "Removing $APT_PPA"
	run_root add-apt-repository --remove -y --no-update "$APT_PPA" || log_warn "could not remove $APT_PPA, remove it manually"
	pm_refresh || true
}

tp_removal_hint() {
	printf 'sudo add-apt-repository --remove %s\n' "$APT_PPA"
}

# ---------------------------------------------------------------------------
# Version 1.x leftovers.
# ---------------------------------------------------------------------------

# pm_legacy_files : print files from a 1.x installation that no package owns.
pm_legacy_files() {
	local f locale_files=()
	shopt -s nullglob
	locale_files=(/usr/share/locale/*/LC_MESSAGES/xfce4-docklike-plugin.mo)
	shopt -u nullglob
	for f in "${APT_LEGACY_FILES[@]}" "${locale_files[@]}"; do
		if [[ -e $f ]] && ! pm_owns "$f"; then
			printf '%s\n' "$f"
		fi
	done
}
