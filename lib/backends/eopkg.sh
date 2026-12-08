# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Backend for Solus (eopkg). The backend interface is described in
# docs/DESIGN.md. Package names were checked against the getsolus/packages
# recipes (pspec_x86_64.xml lists the .pc files of each -devel package).

# shellcheck disable=SC2034 # read by install.sh
PM_LABEL='eopkg'

pm_init() {
	require_commands eopkg
}

pm_refresh() {
	run_root eopkg update-repo
}

# 'eopkg info' prints, for a package found in a binary repository:
#   Package found in Solus repository:
#   Name: xfce4-docklike-plugin, version: 0.5.0, release: 5
pm_query() {
	local out version
	out=$(LC_ALL=C eopkg info "$1" 2>/dev/null) || return 1
	version=$(awk '
		/^Package found in .* repository/ { found = 1; next }
		found && /^Name *:/ {
			if (match($0, /version: [^,]+/)) { print substr($0, RSTART + 9, RLENGTH - 9) }
			exit
		}' <<<"$out")
	[[ -n $version ]] || return 1
	printf '%s\n' "$version"
}

pm_installed() {
	local out
	out=$(LC_ALL=C eopkg info "$1" 2>/dev/null) || return 1
	[[ $out == *"Installed package:"* ]]
}

# _eopkg COMMAND ARGS... : options are parsed per command, so --yes-all goes
# after the command name.
_eopkg() {
	local command=$1
	shift
	if ((ASSUME_YES)); then
		run_root eopkg "$command" --yes-all "$@"
	else
		run_root eopkg "$command" "$@"
	fi
}

pm_install() {
	local -a packages=() components=()
	local p
	# Entries written "@name" are components (e.g. @system.devel).
	for p in "$@"; do
		if [[ $p == @* ]]; then
			components+=("${p#@}")
		else
			packages+=("$p")
		fi
	done
	for p in "${components[@]}"; do
		_eopkg install --component "$p"
	done
	if ((${#packages[@]})); then
		_eopkg install "${packages[@]}"
	fi
}

pm_remove() {
	_eopkg remove "$@"
}

pm_windowing_version() {
	pm_query libxfce4windowing-devel
}

pm_panel_dev_available() {
	pm_query xfce4-panel-devel >/dev/null
}

pm_build_deps() {
	case $1 in
	common)
		printf '%s\n' @system.devel git tar glib2-devel libgtk-3-devel libcairo-devel libx11-devel \
			xfce4-panel-devel libxfce4ui-devel libxfce4util-devel
		;;
	meson)
		printf '%s\n' meson ninja libxfce4windowing-devel libxi-devel libgtk-layer-shell-devel
		;;
	autotools)
		printf '%s\n' xfce4-dev-tools intltool libwnck-devel
		;;
	esac
}

# The plugin is in the official Solus repository.
pm_third_party() {
	return 1
}
