# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Backend for Fedora, RHEL and their rebuilds (DNF 4 and DNF 5).
# The backend interface is described in docs/DESIGN.md.
#
# Build dependencies use pkgconfig(...) capabilities: they map one to one to
# the dependency() calls of the upstream build and do not depend on how each
# distribution names its -devel packages.

# shellcheck disable=SC2034 # read by install.sh
PM_LABEL='DNF'

pm_init() {
	require_commands dnf rpm
}

# DNF refreshes expired metadata by itself before each transaction.
pm_refresh() {
	log_debug "dnf: metadata is refreshed automatically when it expires"
}

_dnf_repoquery_version() {
	local out
	# Nothing found is an empty answer; a failure (unreachable repository,
	# since skip_if_unavailable is off by default) is reported as such.
	out=$(LC_ALL=C dnf -q repoquery --latest-limit=1 --queryformat '%{version}\n' "$@" 2>/dev/null) || return 2
	out=$(sed -n '/./{p;q;}' <<<"$out")
	[[ -n $out ]] || return 1
	printf '%s\n' "$out"
}

pm_query() {
	_dnf_repoquery_version "$1"
}

pm_installed() {
	rpm -q --quiet "$1" 2>/dev/null
}

pm_owns() {
	rpm -qf --quiet "$1" 2>/dev/null
}

pm_install() {
	local -a flags=()
	((ASSUME_YES)) && flags+=(-y)
	run_root dnf install "${flags[@]}" "$@"
}

pm_remove() {
	local -a flags=()
	((ASSUME_YES)) && flags+=(-y)
	run_root dnf remove "${flags[@]}" "$@"
}

pm_windowing_version() {
	_dnf_repoquery_version --whatprovides 'pkgconfig(libxfce4windowing-0)'
}

pm_panel_dev_available() {
	_dnf_repoquery_version --whatprovides 'pkgconfig(libxfce4panel-2.0)' >/dev/null
}

pm_build_deps() {
	case $1 in
	common)
		printf '%s\n' gcc gcc-c++ make git gettext pkgconf-pkg-config tar findutils \
			'pkgconfig(glib-2.0)' 'pkgconfig(gio-unix-2.0)' 'pkgconfig(gtk+-3.0)' \
			'pkgconfig(cairo)' 'pkgconfig(x11)' 'pkgconfig(libxfce4panel-2.0)' \
			'pkgconfig(libxfce4ui-2)' 'pkgconfig(libxfce4util-1.0)'
		;;
	meson)
		printf '%s\n' meson ninja-build 'pkgconfig(libxfce4windowing-0)' 'pkgconfig(xi)' \
			'pkgconfig(gtk-layer-shell-0)'
		;;
	autotools)
		printf '%s\n' xfce4-dev-tools intltool autoconf automake libtool 'pkgconfig(libwnck-3.0)'
		;;
	esac
}

# No third-party source: the plugin is in the official Fedora repositories
# (Fedora 43 and later). A COPR exists but its state could not be verified,
# and adding a COPR grants its owner root-level trust on the machine.
pm_third_party() {
	return 1
}

# Hint printed when the plugin is not found, for RHEL rebuilds where Xfce
# comes from EPEL.
pm_not_found_hint() {
	case " $OS_ID $OS_ID_LIKE " in
	*" rhel "* | *" centos "* | *" rocky "* | *" almalinux "*)
		printf '%s\n' "On RHEL and its rebuilds, Xfce packages come from EPEL, which also needs the CRB repository: enable both (https://docs.fedoraproject.org/en-US/epel/getting-started/) and try again."
		;;
	esac
}
