# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Backend for Mageia (urpmi), plus the community MLO repository as a
# third-party source. The backend interface is described in docs/DESIGN.md.

# shellcheck disable=SC2034 # read by install.sh
PM_LABEL='urpmi'

# MLO: repository of the French Mageia community (mageialinux-online.org).
# URL layout taken from the MLO wiki, "Dépôts supplémentaires pour Mageia".
readonly MLO_BASE_URL='https://repository.mageialinux-online.org'
# Mageia releases for which MLO is expected to provide the plugin while the
# official repositories do not. The plugin entered Mageia in cauldron
# (12/2023), after Mageia 9 was released.
readonly -a MLO_RELEASES=(9)
# Mageia 9 support ended three months after the release of Mageia 10.
readonly MLO_EOL_DATE='2026-09-30'

# Media added by tp_install, removed again by tp_rollback.
MLO_ADDED_MEDIA=()

pm_init() {
	require_commands urpmi urpmq rpm
}

pm_refresh() {
	run_root urpmi.update -a
}

# _nvra_version NAME-VERSION-RELEASE.ARCH : print VERSION.
_nvra_version() {
	local x=$1
	x=${x%.*} # drop .arch
	x=${x%-*} # drop -release
	printf '%s\n' "${x##*-}"
}

# _urpmq_version ARGS... : highest version among the packages urpmq prints.
_urpmq_version() {
	local out entry version
	out=$(LC_ALL=C urpmq -f "$@" 2>/dev/null) || return 1
	version=$(
		tr '|' '\n' <<<"$out" | while IFS= read -r entry; do
			[[ -n $entry ]] && _nvra_version "$entry"
		done | LC_ALL=C sort -V | tail -n 1
	)
	[[ -n $version ]] || return 1
	printf '%s\n' "$version"
}

pm_query() {
	_urpmq_version "$1"
}

pm_installed() {
	rpm -q --quiet "$1" 2>/dev/null
}

pm_owns() {
	rpm -qf --quiet "$1" 2>/dev/null
}

pm_install() {
	local -a flags=()
	((ASSUME_YES)) && flags+=(--auto)
	run_root urpmi "${flags[@]}" "$@"
}

pm_remove() {
	local -a flags=()
	((ASSUME_YES)) && flags+=(--auto)
	run_root urpme "${flags[@]}" "$@"
}

pm_windowing_version() {
	_urpmq_version --whatprovides 'pkgconfig(libxfce4windowing-0)'
}

pm_panel_dev_available() {
	_urpmq_version --whatprovides 'pkgconfig(libxfce4panel-2.0)' >/dev/null
}

# urpmi resolves pkgconfig(...) capabilities like DNF does.
pm_build_deps() {
	case $1 in
	common)
		printf '%s\n' gcc gcc-c++ make git gettext pkgconf tar findutils \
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

# ---------------------------------------------------------------------------
# Third-party source: MLO.
# ---------------------------------------------------------------------------

_mlo_arch() {
	case $(os_arch) in
	x86_64) echo x86_64 ;;
	i?86) echo i586 ;;
	*) return 1 ;;
	esac
}

_mlo_url() {
	printf '%s/%s/%s\n' "$MLO_BASE_URL" "$OS_VERSION_ID" "$(_mlo_arch)"
}

pm_third_party() {
	_mlo_arch >/dev/null || return 1
	local release
	for release in "${MLO_RELEASES[@]}"; do
		if [[ $OS_VERSION_ID == "$release" ]]; then
			echo mlo
			return 0
		fi
	done
	return 1
}

tp_describe() {
	cat <<EOF
The plugin is not in the official Mageia ${OS_VERSION_ID} repositories. The community
MLO repository (Mageia Linux Online) packages Xfce extras for this release.
MLO is not run by Mageia: its packages get no review or quality control
from the Mageia team. Note that Mageia ${OS_VERSION_ID} reached its end of life on
${MLO_EOL_DATE}: upgrading to Mageia 10, which packages the plugin, is the
better fix. If you choose MLO, the media of this distribution tree are added
to urpmi:
    $(_mlo_url)
and removed again if they turn out not to provide the plugin.
EOF
}

_urpmi_media() {
	LC_ALL=C urpmq --list-media 2>/dev/null | LC_ALL=C sort
}

# _mlo_record_added_media BEFORE : set MLO_ADDED_MEDIA to the media that
# are configured now and were not in BEFORE.
_mlo_record_added_media() {
	local before=$1 after
	after=$(_urpmi_media) || after=''
	mapfile -t MLO_ADDED_MEDIA < <(LC_ALL=C comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed '/^$/d')
	log_debug "media added: ${MLO_ADDED_MEDIA[*]:-none}"
}

# Called from a condition: every step checks its own status.
tp_install() {
	local before
	# The media added are found by difference: without a reliable "before",
	# a rollback would remove the distribution's own media.
	if ! before=$(_urpmi_media) || [[ -z $before ]]; then
		log_error "could not list the urpmi media (is another urpmi running?): MLO was not added."
		return 1
	fi
	if ! run_root urpmi.addmedia --distrib "$(_mlo_url)"; then
		# It may have added some media before failing.
		((DRY_RUN)) || _mlo_record_added_media "$before"
		tp_rollback
		return 1
	fi
	if ((DRY_RUN)); then
		pm_install "$PLUGIN_PACKAGE"
		return
	fi
	_mlo_record_added_media "$before"
	if ! pm_query "$PLUGIN_PACKAGE" >/dev/null; then
		log_warn "MLO does not provide $PLUGIN_PACKAGE for Mageia $OS_VERSION_ID."
		tp_rollback
		return 1
	fi
	if ! pm_install "$PLUGIN_PACKAGE"; then
		tp_rollback
		return 1
	fi
}

tp_rollback() {
	if ((${#MLO_ADDED_MEDIA[@]} == 0)); then
		return 0
	fi
	log_info "Removing the MLO media: ${MLO_ADDED_MEDIA[*]}"
	run_root urpmi.removemedia "${MLO_ADDED_MEDIA[@]}" || log_warn "could not remove the MLO media, remove them with urpmi.removemedia"
}

tp_removal_hint() {
	printf '%s\n' "urpmq --list-media, then: sudo urpmi.removemedia <MLO media names>"
}
