#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# install.sh as a process: options, exit codes, and complete dry runs with
# stubbed package managers (a stub that would change the system fails).

setup() {
	load test_helper
	INSTALLER="$REPO_ROOT/install.sh"
	# Never prompt, never become root for real.
	export PROMPT_IN=/nonexistent/tty
	stub_command sudo 'echo "sudo must not run in these tests" >&2; exit 99'
}

# fake_apt : apt-cache policy PKG prints $APT_POLICIES/PKG if it exists;
# apt-get and dpkg-query behave as on a system without the plugin.
fake_apt() {
	export APT_POLICIES="$BATS_TEST_TMPDIR/policies"
	mkdir -p -- "$APT_POLICIES"
	stub_command apt-cache '[[ -r $APT_POLICIES/$2 ]] && cat -- "$APT_POLICIES/$2"; exit 0'
	stub_command apt-get 'echo "apt-get must not run in dry-run mode" >&2; exit 99'
	stub_command dpkg-query 'exit 1'
}

# apt_candidate PACKAGE VERSION
apt_candidate() {
	printf '%s:\n  Installed: (none)\n  Candidate: %s\n' "$1" "$2" >"$APT_POLICIES/$1"
}

@test "--help prints the usage and exits 0" {
	run bash "$INSTALLER" --help
	[ "$status" -eq 0 ]
	[[ ${lines[0]} == 'Usage: install.sh [OPTIONS]' ]]
	[[ $output == *'--method METHOD'* ]]
	[[ $output == *'(0.5.1 0.4.2; default: chosen from your libraries)'* ]]
}

@test "--version prints the installer version" {
	run bash "$INSTALLER" --version
	[ "$status" -eq 0 ]
	[[ $output =~ ^xfce4-docklike-installer\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "usage errors exit with 2" {
	local args
	for args in '--bogus' '--method' '--method=bogus' '--plugin-version 9.9' \
		'--method repo --plugin-version 0.4.2' '--source-url' 'extra-argument'; do
		# shellcheck disable=SC2086 # word splitting wanted
		run bash "$INSTALLER" $args
		if [[ $status -ne 2 ]]; then
			printf '%s: exit status %s\n%s\n' "$args" "$status" "$output" >&2
			return 1
		fi
	done
}

@test "--opt=value is accepted like --opt value" {
	run bash "$INSTALLER" --method=source --plugin-version=0.4.2 --help
	[ "$status" -eq 0 ]
}

@test "running with sh fails with a clear message (exit 3)" {
	if sh -c '[ -n "${BASH_VERSION:-}" ]'; then
		skip "sh is bash on this system"
	fi
	run sh "$INSTALLER" --help
	[ "$status" -eq 3 ]
	[[ $output == *'bash 4.4 or later is required'* ]]
}

@test "script.sh still works and points to install.sh" {
	run bash "$REPO_ROOT/script.sh" --version
	[ "$status" -eq 0 ]
	[[ $output == *'script.sh is deprecated'* ]]
	[[ $output == *xfce4-docklike-installer* ]]
}

@test "an unsupported distribution exits with 3" {
	export OS_RELEASE_FILE="$FIXTURES/os-release/alpine"
	run bash "$INSTALLER" --dry-run
	[ "$status" -eq 3 ]
	[[ $output == *'(ID=alpine) is not supported'* ]]
}

@test "NixOS is out of scope (exit 3)" {
	export OS_RELEASE_FILE="$FIXTURES/os-release/nixos"
	run bash "$INSTALLER" --dry-run
	[ "$status" -eq 3 ]
	[[ $output == *'out of scope'* ]]
}

@test "Ubuntu 26.04 dry run: the package comes from the archive" {
	export OS_RELEASE_FILE="$FIXTURES/os-release/ubuntu-26.04"
	fake_apt
	apt_candidate xfce4-docklike-plugin 0.5.1-2
	run bash "$INSTALLER" --dry-run
	[ "$status" -eq 0 ]
	[[ $output == *'xfce4-docklike-plugin 0.5.1 is available from your configured repositories'* ]]
	[[ $output == *'[dry-run] '*'apt-get install xfce4-docklike-plugin'* ]]
	[[ $output == *'Dry run finished: nothing was changed.'* ]]
}

@test "Ubuntu 24.04 dry run: the PPA is described, the default is a 0.4.2 source build" {
	export OS_RELEASE_FILE="$FIXTURES/os-release/ubuntu-24.04"
	fake_apt
	apt_candidate libxfce4windowing-0-dev 4.19.3-1build1
	apt_candidate libxfce4panel-2.0-dev 4.18.4-1build2
	run bash "$INSTALLER" --dry-run
	[ "$status" -eq 0 ]
	[[ $output == *'ppa:xubuntu-dev/extras'* ]]
	[[ $output == *'-> Build a pinned upstream release from source (dry-run)'* ]]
	[[ $output == *'Upstream release 0.4.2 selected: libxfce4windowing 4.19.3 is older than 4.19.4'* ]]
	[[ $output == *'refs/tags/xfce4-docklike-plugin-0.4.2'* ]]
	[[ $output == *'./autogen.sh'* ]]
	[[ $output != *'add-apt-repository'* ]]
}

@test "Ubuntu 26.04 dry run: --method third-party has nothing to offer (exit 3)" {
	export OS_RELEASE_FILE="$FIXTURES/os-release/ubuntu-26.04"
	fake_apt
	run bash "$INSTALLER" --dry-run --method third-party
	[ "$status" -eq 3 ]
}

@test "Mageia 9 dry run: MLO is described, the default is a source build" {
	export OS_RELEASE_FILE="$FIXTURES/os-release/mageia-9"
	export FIXTURES
	stub_command uname '[[ ${1:-} == -m ]] && echo x86_64 || exec /usr/bin/env -i uname "$@"'
	stub_command rpm 'exit 1'
	stub_command urpmi 'exit 99'
	stub_command urpmq '
		case "$*" in
		*"pkgconfig(libxfce4windowing-0)"*) cat "$FIXTURES/pm/urpmq.single" ;;
		*"pkgconfig(libxfce4panel-2.0)"*) echo lib64xfce4panel2.0-devel-4.18.4-1.mga9.x86_64 ;;
		*) exit 1 ;;
		esac'
	run bash "$INSTALLER" --dry-run
	[ "$status" -eq 0 ]
	[[ $output == *'MLO repository (Mageia Linux Online)'* ]]
	[[ $output == *'repository.mageialinux-online.org/9/x86_64'* ]]
	[[ $output == *'Upstream release 0.4.2 selected'* ]]
	[[ $output == *"urpmi gcc gcc-c++"*'pkgconfig\(libxfce4panel-2.0\)'* ]]
}

@test "uninstall dry run with nothing installed" {
	export OS_RELEASE_FILE="$FIXTURES/os-release/ubuntu-26.04"
	export DOCKLIKE_STATE_DIR="$BATS_TEST_TMPDIR/state"
	fake_apt
	run bash "$INSTALLER" --dry-run --uninstall
	[ "$status" -eq 0 ]
	[[ $output == *'Nothing to remove'* ]]
}
