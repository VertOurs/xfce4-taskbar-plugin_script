#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Package-manager backends: interface contract and output parsers. The
# package-manager commands are replaced by shell functions that print
# fixtures (see fixtures/README.md for where each fixture comes from).

setup() {
	load test_helper
}

readonly BACKENDS=(apt pacman dnf zypper urpmi eopkg moss)
readonly INTERFACE=(pm_init pm_refresh pm_query pm_installed pm_install pm_remove
	pm_windowing_version pm_panel_dev_available pm_build_deps pm_third_party)
readonly THIRD_PARTY_INTERFACE=(tp_describe tp_install tp_rollback tp_removal_hint)

@test "every backend implements the interface" {
	local backend fn
	for backend in "${BACKENDS[@]}"; do
		(
			load_installer "$backend"
			[[ -n $PM_LABEL ]] || {
				echo "$backend: no PM_LABEL" >&2
				exit 1
			}
			for fn in "${INTERFACE[@]}"; do
				declare -F "$fn" >/dev/null || {
					echo "$backend: $fn missing" >&2
					exit 1
				}
			done
		)
	done
}

@test "backends with a third-party source implement its interface" {
	local backend fn
	for backend in apt pacman urpmi; do
		(
			load_installer "$backend"
			for fn in "${THIRD_PARTY_INTERFACE[@]}"; do
				declare -F "$fn" >/dev/null || {
					echo "$backend: $fn missing" >&2
					exit 1
				}
			done
		)
	done
}

@test "every backend lists build dependencies without duplicates" {
	local backend kind
	for backend in "${BACKENDS[@]}"; do
		for kind in meson autotools; do
			(
				load_installer "$backend"
				deps=$(pm_build_deps common && pm_build_deps "$kind")
				[[ $(wc -l <<<"$deps") -ge 8 ]] || {
					echo "$backend/$kind: too few" >&2
					exit 1
				}
				dups=$(sort <<<"$deps" | uniq -d)
				[[ -z $dups ]] || {
					echo "$backend/$kind: duplicated $dups" >&2
					exit 1
				}
			)
		done
	done
}

# --- APT -------------------------------------------------------------------

@test "apt: the candidate version is read from apt-cache policy" {
	load_installer apt
	apt-cache() { cat "$FIXTURES/pm/apt-cache-policy.available"; }
	run pm_query xfce4-docklike-plugin
	[ "$status" -eq 0 ]
	[ "$output" = 0.5.1 ]
}

@test "apt: epoch and Debian revision are dropped" {
	load_installer apt
	apt-cache() { cat "$FIXTURES/pm/apt-cache-policy.epoch"; }
	[ "$(pm_query libxfce4windowing-0-dev)" = 4.19.3 ]
}

@test "apt: no candidate and unknown packages mean not available" {
	load_installer apt
	apt-cache() { cat "$FIXTURES/pm/apt-cache-policy.none"; }
	run ! pm_query xfce4-docklike-plugin
	# apt-cache policy prints nothing (and succeeds) for unknown packages.
	apt-cache() { :; }
	run ! pm_query no-such-package
}

@test "apt: the refresh fails when a repository cannot be fetched" {
	load_installer apt
	DRY_RUN=1
	run pm_refresh
	[[ $output == *'apt-get update --error-on=any'* ]]
}

@test "apt: only the 'installed' dpkg state counts as installed" {
	load_installer apt
	dpkg-query() { printf '%s' "$DPKG_STATUS"; }
	DPKG_STATUS=installed
	pm_installed xfce4-docklike-plugin
	DPKG_STATUS=config-files
	run ! pm_installed xfce4-docklike-plugin
}

@test "apt: the PPA is offered on Ubuntu 22.04, 24.04 and Linux Mint 22 only" {
	load_installer apt
	use_os ubuntu-22.04
	[ "$(pm_third_party)" = ppa ]
	use_os ubuntu-24.04
	[ "$(pm_third_party)" = ppa ]
	use_os linuxmint-22
	[ "$(pm_third_party)" = ppa ]
	use_os ubuntu-26.04
	run ! pm_third_party
	use_os debian-12
	run ! pm_third_party
}

@test "apt: a failure to add the PPA is rolled back" {
	load_installer apt
	use_os ubuntu-24.04
	ROOT_CMD=()
	CALLS="$BATS_TEST_TMPDIR/calls"
	add-apt-repository() {
		echo "add-apt-repository $*" >>"$CALLS"
		[[ " $* " == *' --remove '* ]]
	}
	apt-get() { echo "apt-get $*" >>"$CALLS"; }
	run tp_install
	[ "$status" -eq 1 ]
	grep -qx 'add-apt-repository -y --no-update ppa:xubuntu-dev/extras' "$CALLS"
	grep -qx 'add-apt-repository --remove -y --no-update ppa:xubuntu-dev/extras' "$CALLS"
}

@test "apt: the PPA is removed again when it does not provide the plugin" {
	load_installer apt
	use_os ubuntu-24.04
	ROOT_CMD=()
	CALLS="$BATS_TEST_TMPDIR/calls"
	add-apt-repository() { echo "add-apt-repository $*" >>"$CALLS"; }
	apt-get() { echo "apt-get $*" >>"$CALLS"; }
	apt-cache() { :; }
	run tp_install
	[ "$status" -eq 1 ]
	grep -q -- '--remove' "$CALLS"
	run ! grep -q 'apt-get install' "$CALLS"
}

# --- pacman ----------------------------------------------------------------

@test "pacman: the version is read from pacman -Si" {
	load_installer pacman
	pacman() { cat "$FIXTURES/pm/pacman-si"; }
	[ "$(pm_query xfce4-docklike-plugin)" = 0.5.0 ]
}

@test "pacman: a package missing from the sync databases is not available" {
	load_installer pacman
	pacman() {
		echo "error: package '$2' was not found" >&2
		return 1
	}
	run ! pm_query xfce4-docklike-plugin
}

# pacman -Q resolves names that are only provided, as the real pacman does:
# the AUR package provides xfce4-docklike-plugin.
pacman_with_aur_package() {
	pacman() {
		case ${*: -1} in
		xfce4-docklike-plugin | xfce4-docklike-plugin-git) echo xfce4-docklike-plugin-git ;;
		xfce4-docklike-plugin-git-debug) echo xfce4-docklike-plugin-git-debug ;;
		*) return 1 ;;
		esac
	}
}

@test "pacman: the AUR package counts as an installed plugin, under its real name" {
	load_installer pacman
	pacman_with_aur_package
	plugin_installed_package
	[ "$INSTALLED_PACKAGE" = xfce4-docklike-plugin-git ]
}

@test "pacman: removing a package also removes its -debug package" {
	load_installer pacman
	pacman_with_aur_package
	DRY_RUN=1
	run pm_remove xfce4-docklike-plugin-git
	[[ $output == *'pacman -R xfce4-docklike-plugin-git xfce4-docklike-plugin-git-debug'* ]]
	pacman() { [[ ${*: -1} == xfce4-docklike-plugin ]] && echo xfce4-docklike-plugin; }
	run pm_remove xfce4-docklike-plugin
	[[ $output == *'pacman -R xfce4-docklike-plugin'* && $output != *debug* ]]
}

@test "pacman: databases are never synchronised alone (no pacman -Sy)" {
	load_installer pacman
	DRY_RUN=1
	run pm_refresh
	[[ $output != *pacman* ]]
	run pm_install foo
	[[ $output == *'pacman -S --needed foo'* ]]
}

# --- DNF -------------------------------------------------------------------

@test "dnf: the first non-empty line of repoquery is the version" {
	load_installer dnf
	dnf() { printf '\n0.5.1\n'; }
	[ "$(pm_query xfce4-docklike-plugin)" = 0.5.1 ]
	dnf() { :; }
	run pm_query xfce4-docklike-plugin
	[ "$status" -eq 1 ]
}

@test "dnf: a failing repoquery is an error, not an absent package" {
	load_installer dnf
	dnf() { return 1; }
	run pm_query xfce4-docklike-plugin
	[ "$status" -eq 2 ]
}

@test "dnf: the EPEL hint is shown on RHEL rebuilds only" {
	load_installer dnf
	use_os almalinux-9
	[[ $(pm_not_found_hint) == *EPEL* ]]
	use_os fedora-43
	[ -z "$(pm_not_found_hint)" ]
}

# --- zypper ----------------------------------------------------------------

@test "zypper: rows for other package names are ignored" {
	load_installer zypper
	zypper() { cat "$FIXTURES/pm/zypper-search.name"; }
	[ "$(pm_query xfce4-docklike-plugin)" = 0.5.1 ]
}

@test "zypper: the highest version of a capability is reported" {
	load_installer zypper
	zypper() { cat "$FIXTURES/pm/zypper-search.provides"; }
	[ "$(pm_windowing_version)" = 4.20.4 ]
}

@test "zypper: no match (exit 104) means not available" {
	load_installer zypper
	zypper() {
		echo 'No matching items found.'
		return 104
	}
	run pm_query xfce4-docklike-plugin
	[ "$status" -eq 1 ]
}

@test "zypper: an unreadable repository (exit 106) is an error unless another one has the plugin" {
	load_installer zypper
	zypper() { return 106; }
	run pm_query xfce4-docklike-plugin
	[ "$status" -eq 2 ]
	zypper() {
		cat "$FIXTURES/pm/zypper-search.name"
		return 106
	}
	[ "$(pm_query xfce4-docklike-plugin)" = 0.5.1 ]
}

# --- urpmi -----------------------------------------------------------------

@test "urpmi: the version is extracted from urpmq's NVRA output" {
	load_installer urpmi
	urpmq() { cat "$FIXTURES/pm/urpmq.single"; }
	[ "$(pm_windowing_version)" = 4.19.1 ]
}

@test "urpmi: the highest of several alternatives is reported" {
	load_installer urpmi
	urpmq() { cat "$FIXTURES/pm/urpmq.alternatives"; }
	[ "$(pm_windowing_version)" = 4.20.1 ]
}

@test "urpmi: an unknown package is not available" {
	load_installer urpmi
	urpmq() {
		echo "No package named $2" >&2
		return 1
	}
	run ! pm_query xfce4-docklike-plugin
}

@test "urpmi: MLO is offered on Mageia 9 for x86_64 and i586 only" {
	load_installer urpmi
	use_os mageia-9
	os_arch() { echo x86_64; }
	[ "$(pm_third_party)" = mlo ]
	[ "$(_mlo_url)" = https://repository.mageialinux-online.org/9/x86_64 ]
	os_arch() { echo i686; }
	[ "$(_mlo_url)" = https://repository.mageialinux-online.org/9/i586 ]
	os_arch() { echo aarch64; }
	run ! pm_third_party
	os_arch() { echo x86_64; }
	use_os mageia-cauldron
	run ! pm_third_party
}

@test "urpmi: media added by a failed urpmi.addmedia are removed again" {
	load_installer urpmi
	use_os mageia-9
	os_arch() { echo x86_64; }
	ROOT_CMD=()
	CALLS="$BATS_TEST_TMPDIR/calls"
	MEDIA="$BATS_TEST_TMPDIR/media"
	printf '%s\n' 'Core Release' >"$MEDIA"
	urpmq() { [[ $1 == --list-media ]] && cat "$MEDIA"; }
	urpmi.addmedia() {
		echo 'MLO Release' >>"$MEDIA"
		return 1
	}
	urpmi.removemedia() { echo "urpmi.removemedia $*" >>"$CALLS"; }
	run tp_install
	[ "$status" -eq 1 ]
	grep -qx 'urpmi.removemedia MLO Release' "$CALLS"
}

@test "urpmi: MLO is not added when the media cannot be listed first" {
	load_installer urpmi
	use_os mageia-9
	os_arch() { echo x86_64; }
	ROOT_CMD=()
	CALLS="$BATS_TEST_TMPDIR/calls"
	: >"$CALLS"
	urpmq() { return 1; }
	urpmi.addmedia() { echo urpmi.addmedia >>"$CALLS"; }
	urpmi.removemedia() { echo urpmi.removemedia >>"$CALLS"; }
	run tp_install
	[ "$status" -eq 1 ]
	[[ $output == *'MLO was not added'* ]]
	[ ! -s "$CALLS" ]
}

@test "urpmi: tp_describe tells that MLO is not part of Mageia" {
	load_installer urpmi
	use_os mageia-9
	os_arch() { echo x86_64; }
	run tp_describe
	[[ $output == *'MLO is not run by Mageia'* ]]
	[[ $output == *'reached its end of life on'* ]]
	[[ $output == *'repository.mageialinux-online.org/9/x86_64'* ]]
}

# --- eopkg -----------------------------------------------------------------

@test "eopkg: the version comes from the repository section of eopkg info" {
	load_installer eopkg
	eopkg() { cat "$FIXTURES/pm/eopkg-info.available"; }
	[ "$(pm_query xfce4-docklike-plugin)" = 0.5.0 ]
	run ! pm_installed xfce4-docklike-plugin
	eopkg() { cat "$FIXTURES/pm/eopkg-info.installed"; }
	pm_installed xfce4-docklike-plugin
}

@test "eopkg: a 0.5.1 build gets gtk-layer-shell (Wayland support)" {
	load_installer eopkg
	pm_build_deps meson | grep -qx libgtk-layer-shell-devel
}

@test "eopkg: components are installed with --component" {
	load_installer eopkg
	DRY_RUN=1 ASSUME_YES=1
	run pm_install @system.devel git tar
	[[ $output == *'eopkg install --yes-all --component system.devel'* ]]
	[[ $output == *'eopkg install --yes-all git tar'* ]]
}

# --- moss ------------------------------------------------------------------

@test "moss: only an exact package name counts as found" {
	load_installer moss
	moss() { cat "$FIXTURES/pm/moss-search.found"; }
	[ "$(pm_query xfce4-docklike-plugin)" = '?' ]
	moss() { cat "$FIXTURES/pm/moss-search.partial"; }
	run ! pm_query xfce4-docklike-plugin
}

@test "moss: a provider lookup succeeds when a package is listed" {
	load_installer moss
	moss() {
		[[ "$*" == 'search --provides pkgconfig libxfce4windowing-0' ]] || return 1
		cat "$FIXTURES/pm/moss-search.provider"
	}
	[ "$(pm_windowing_version)" = '?' ]
	moss() { :; }
	run ! pm_windowing_version
	run ! pm_panel_dev_available
}

@test "moss: the hint explains that aerynOS has no Xfce" {
	load_installer moss
	[[ $(pm_not_found_hint) == *'does not provide Xfce'* ]]
}
