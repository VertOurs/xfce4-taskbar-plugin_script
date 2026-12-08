#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Distribution detection: os-release parsing and backend selection.

setup() {
	load test_helper
	load_installer
}

detect() {
	use_os "$1"
	os_detect_backend
}

# assert_backend EXPECTED FIXTURE... : each fixture maps to EXPECTED.
assert_backend() {
	local expected=$1 fixture
	shift
	for fixture in "$@"; do
		run detect "$fixture"
		if [[ $status -ne 0 || $output != "$expected" ]]; then
			printf '%s: expected "%s", got "%s" (status %s)\n' "$fixture" "$expected" "$output" "$status" >&2
			return 1
		fi
	done
}

@test "Debian, Ubuntu and Linux Mint use APT" {
	assert_backend apt debian-12 debian-13 ubuntu-22.04 ubuntu-24.04 ubuntu-26.04 linuxmint-22
}

@test "Arch Linux and Manjaro use pacman" {
	assert_backend pacman arch manjaro
}

@test "Fedora and RHEL rebuilds use DNF" {
	assert_backend dnf fedora-43 almalinux-9
}

@test "openSUSE Tumbleweed and Leap use zypper" {
	assert_backend zypper opensuse-tumbleweed opensuse-leap-15.6
}

@test "Mageia uses urpmi although its ID_LIKE mentions fedora" {
	assert_backend urpmi mageia-9 mageia-cauldron
}

@test "Solus uses eopkg" {
	assert_backend eopkg solus
}

@test "aerynOS uses moss" {
	assert_backend moss aerynos
}

@test "NixOS is reported as out of scope (status 2)" {
	run detect nixos
	[ "$status" -eq 2 ]
	[ -z "$output" ]
}

@test "an unknown distribution is reported as unsupported (status 1)" {
	run detect alpine
	[ "$status" -eq 1 ]
	[ -z "$output" ]
}

@test "values are unquoted, lower-cased and CRLF line endings are tolerated" {
	use_os unquoted-crlf
	[ "$OS_ID" = debian ]
	[ "$OS_VERSION_ID" = 13 ]
	[ -z "$OS_ID_LIKE" ]
	[ "$OS_PRETTY_NAME" = "Test system" ]
}

@test "Linux Mint exposes the Ubuntu release it is based on" {
	use_os linuxmint-22
	[ "$OS_ID" = linuxmint ]
	[ "$OS_UBUNTU_CODENAME" = noble ]
}

@test "os-release is parsed, never executed" {
	local marker="$BATS_TEST_TMPDIR/executed"
	printf 'ID=$(touch %s)\nPRETTY_NAME="`touch %s`"\n' "$marker" "$marker" >"$BATS_TEST_TMPDIR/os-release"
	OS_RELEASE_FILE="$BATS_TEST_TMPDIR/os-release"
	os_load
	[ ! -e "$marker" ]
	[[ $OS_ID == '$(touch '* ]]
}

@test "a file without ID is rejected as unsupported (exit 3)" {
	printf 'NAME="Nameless"\n' >"$BATS_TEST_TMPDIR/os-release"
	OS_RELEASE_FILE="$BATS_TEST_TMPDIR/os-release"
	run os_load
	[ "$status" -eq 3 ]
	[[ $output == *"no ID in"* ]]
}
