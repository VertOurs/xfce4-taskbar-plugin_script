# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Backend for openSUSE Tumbleweed, Slowroll, Leap and SLE (zypper).
# The backend interface is described in docs/DESIGN.md.

# shellcheck disable=SC2034 # read by install.sh
PM_LABEL='zypper'

pm_init() {
	require_commands zypper rpm
}

pm_refresh() {
	if ((ASSUME_YES)); then
		run_root zypper --non-interactive refresh
	else
		run_root zypper refresh
	fi
}

# _zypper_search_version ARGS... : run 'zypper search --details' and print
# the highest version found. When the search is by name, rows for other
# names are ignored.
_zypper_search_version() {
	local name=$1 out version status=0
	shift
	# zypper exits 104 when nothing matches and 106 when a repository could
	# not be refreshed: the table is parsed whatever the exit status, and an
	# empty one only means "absent" when zypper could read every repository.
	out=$(LC_ALL=C zypper --non-interactive --quiet search --details --match-exact --type package "$@" 2>/dev/null) || status=$?
	version=$(awk -F'|' -v want="$name" '
		NF >= 6 {
			n = $2; v = $4
			gsub(/^[ \t]+|[ \t]+$/, "", n)
			gsub(/^[ \t]+|[ \t]+$/, "", v)
			if (n == "Name" || v == "" || v == "Version") next
			if (want != "" && n != want) next
			print v
		}' <<<"$out" | LC_ALL=C sort -V | tail -n 1)
	if [[ -z $version ]]; then
		if ((status == 0 || status == 104)); then
			return 1
		fi
		return 2
	fi
	version_normalize "$version"
}

pm_query() {
	_zypper_search_version "$1" "$1"
}

pm_installed() {
	rpm -q --quiet "$1" 2>/dev/null
}

pm_owns() {
	rpm -qf --quiet "$1" 2>/dev/null
}

_zypper() {
	if ((ASSUME_YES)); then
		run_root zypper --non-interactive "$@"
	else
		run_root zypper "$@"
	fi
}

pm_install() {
	_zypper install "$@"
}

pm_remove() {
	_zypper remove "$@"
}

pm_windowing_version() {
	_zypper_search_version '' --provides 'pkgconfig(libxfce4windowing-0)'
}

pm_panel_dev_available() {
	_zypper_search_version '' --provides 'pkgconfig(libxfce4panel-2.0)' >/dev/null
}

pm_build_deps() {
	case $1 in
	common)
		printf '%s\n' gcc gcc-c++ make git gettext-tools pkg-config tar findutils \
			'pkgconfig(glib-2.0)' 'pkgconfig(gio-unix-2.0)' 'pkgconfig(gtk+-3.0)' \
			'pkgconfig(cairo)' 'pkgconfig(x11)' 'pkgconfig(libxfce4panel-2.0)' \
			'pkgconfig(libxfce4ui-2)' 'pkgconfig(libxfce4util-1.0)'
		;;
	meson)
		printf '%s\n' meson ninja 'pkgconfig(libxfce4windowing-0)' 'pkgconfig(xi)' \
			'pkgconfig(gtk-layer-shell-0)'
		;;
	autotools)
		printf '%s\n' xfce4-dev-tools intltool autoconf automake libtool 'pkgconfig(libwnck-3.0)'
		;;
	esac
}

# No third-party source: the plugin is in openSUSE:Factory (Tumbleweed,
# Slowroll) and in the Backports repository of Leap 15.6.
pm_third_party() {
	return 1
}
