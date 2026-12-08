# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Backend for aerynOS, formerly Serpent OS (moss). The backend interface is
# described in docs/DESIGN.md.
#
# As of 2026-12, aerynOS ships GNOME, KDE Plasma, COSMIC and Budgie but no
# Xfce: the recipes repository has neither xfce4-panel nor libxfce4ui. This
# backend therefore mostly detects that situation and says so. Commands
# follow the moss CLI of AerynOS/os-tools ('moss pkg add', 'moss search',
# 'moss repo update', global '-y').

# shellcheck disable=SC2034 # read by install.sh
PM_LABEL='moss'

pm_init() {
	require_commands moss
}

pm_refresh() {
	run_root moss repo update
}

_moss() {
	if ((ASSUME_YES)); then
		run_root moss -y "$@"
	else
		run_root moss "$@"
	fi
}

# _moss_search ARGS... : output of 'moss search' without colours: one
# "name  summary" line per match, nothing when there is none (format of
# moss/src/cli/search.rs in AerynOS/os-tools, checked 2026-12).
_moss_search() {
	LC_ALL=C NO_COLOR=1 moss search "$@" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g'
}

# _moss_has_package NAME [ARGS...] : true when a package is named exactly
# NAME. A plain search matches substrings of names and summaries, so only
# the first column is compared.
_moss_has_package() {
	local name=$1 out
	shift
	out=$(_moss_search "$@" "$name") || return 1
	awk -v want="$name" '$1 == want { found = 1 } END { exit !found }' <<<"$out"
}

# _moss_has_provider KIND NAME : true when a package provides KIND(NAME).
# A provider search is an exact lookup that prints the providing packages.
_moss_has_provider() {
	local out
	out=$(_moss_search --provides "$1" "$2") || return 1
	[[ -n ${out//[[:space:]]/} ]]
}

# Versions are not shown by 'moss search': print "?" (available, version
# unknown).
pm_query() {
	_moss_has_package "$1" || return 1
	echo '?'
}

pm_installed() {
	_moss_has_package "$1" --installed
}

pm_install() {
	_moss pkg add "$@"
}

pm_remove() {
	_moss pkg remove "$@"
}

pm_windowing_version() {
	_moss_has_provider pkgconfig libxfce4windowing-0 || return 1
	echo '?'
}

pm_panel_dev_available() {
	_moss_has_provider pkgconfig libxfce4panel-2.0
}

# moss installs providers such as pkgconfig(name) and binary(name), which
# avoids guessing package names.
pm_build_deps() {
	case $1 in
	common)
		printf '%s\n' 'binary(cc)' 'binary(c++)' 'binary(make)' 'binary(git)' 'binary(msgfmt)' \
			'binary(pkg-config)' 'binary(tar)' \
			'pkgconfig(glib-2.0)' 'pkgconfig(gio-unix-2.0)' 'pkgconfig(gtk+-3.0)' \
			'pkgconfig(cairo)' 'pkgconfig(x11)' 'pkgconfig(libxfce4panel-2.0)' \
			'pkgconfig(libxfce4ui-2)' 'pkgconfig(libxfce4util-1.0)'
		;;
	meson)
		printf '%s\n' 'binary(meson)' 'binary(ninja)' 'pkgconfig(libxfce4windowing-0)' \
			'pkgconfig(xi)' 'pkgconfig(gtk-layer-shell-0)'
		;;
	autotools)
		printf '%s\n' 'binary(xdt-autogen)' 'binary(intltoolize)' 'binary(autoconf)' \
			'binary(automake)' 'binary(libtoolize)' 'pkgconfig(libwnck-3.0)'
		;;
	esac
}

pm_third_party() {
	return 1
}

pm_not_found_hint() {
	printf '%s\n' "aerynOS does not provide Xfce (no xfce4-panel in its repositories as of 2026-12), so the plugin has nothing to plug into."
}
