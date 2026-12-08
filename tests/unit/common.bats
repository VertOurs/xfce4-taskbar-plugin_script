#!/usr/bin/env bats
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Shared helpers: versions, command execution, prompts.

setup() {
	load test_helper
	load_installer
}

@test "version_normalize keeps only the upstream version" {
	[ "$(version_normalize 0.5.1)" = 0.5.1 ]
	[ "$(version_normalize 0.5.1-2)" = 0.5.1 ]
	[ "$(version_normalize 0.4.2-1build1)" = 0.4.2 ]
	[ "$(version_normalize 1:4.19.3+dfsg-1ubuntu2)" = 4.19.3 ]
	[ "$(version_normalize 4.20.2-1.1)" = 4.20.2 ]
}

@test "version_ge accepts equal and newer versions" {
	version_ge 4.19.4 4.19.4
	version_ge 4.20.0 4.19.4
	version_ge 4.19.10 4.19.4
}

@test "version_ge rejects older versions" {
	run ! version_ge 4.19.3 4.19.4
	run ! version_ge 4.18.6 4.19.4
	run ! version_ge 4.9.99 4.19.4
}

@test "quote_cmd output can be pasted back into a shell" {
	local -a words
	eval "words=($(quote_cmd printf 'a b' "it's" '$HOME' ''))"
	[ "${#words[@]}" -eq 5 ]
	[ "${words[1]}" = 'a b' ]
	[ "${words[2]}" = "it's" ]
	[ "${words[3]}" = '$HOME' ]
	[ -z "${words[4]}" ]
}

@test "run_cmd only prints the command in dry-run mode" {
	DRY_RUN=1
	run run_cmd touch "$BATS_TEST_TMPDIR/file"
	[ "$status" -eq 0 ]
	[[ $output == *'[dry-run] touch '* ]]
	[ ! -e "$BATS_TEST_TMPDIR/file" ]
}

@test "run_cmd reports a failing command and returns its status" {
	run run_cmd sh -c 'exit 7'
	[ "$status" -eq 7 ]
	[[ $output == *'command failed (exit status 7)'* ]]
}

@test "run_root prefixes the privilege command" {
	DRY_RUN=1
	ROOT_CMD=(sudo)
	run run_root apt-get install foo
	[[ $output == *'[dry-run] sudo apt-get install foo'* ]]
}

@test "run_in runs inside the directory without moving the caller" {
	local here=$PWD
	run_in "$BATS_TEST_TMPDIR" touch created
	[ -e "$BATS_TEST_TMPDIR/created" ]
	[ "$PWD" = "$here" ]
}

@test "die exits with the given code, or 1" {
	run die 5 "boom"
	[ "$status" -eq 5 ]
	[ "$output" = "error: boom" ]
	run die "plain failure"
	[ "$status" -eq 1 ]
}

@test "require_commands names every missing tool (exit 3)" {
	run require_commands sh no-such-tool-a no-such-tool-b
	[ "$status" -eq 3 ]
	[[ $output == *'no-such-tool-a no-such-tool-b'* ]]
}

@test "confirm uses the default answer on an empty line" {
	prompt_answers ''
	confirm "Continue?" y
	prompt_answers ''
	run ! confirm "Continue?" n
}

@test "confirm understands y, yes and anything else as no" {
	prompt_answers yes
	confirm "Continue?" n
	prompt_answers Y
	confirm "Continue?" n
	prompt_answers nope
	run ! confirm "Continue?" y
}

@test "confirm answers yes without asking with --yes and in dry-run mode" {
	PROMPT_IN=/nonexistent/tty
	ASSUME_YES=1
	confirm "Continue?" n
	ASSUME_YES=0 DRY_RUN=1
	confirm "Continue?" n
}

@test "confirm refuses to guess without a terminal (exit 4)" {
	PROMPT_IN=/nonexistent/tty
	run confirm "Continue?" y
	[ "$status" -eq 4 ]
	[[ $output == *'--yes'* ]]
}

@test "choose asks again until the answer is valid" {
	local result
	prompt_answers 9 abc 2
	choose result 1 "Pick one" first second third
	[ "$result" = 2 ]
	grep -q 'Please answer a number between 1 and 3' "$PROMPT_OUT"
}

@test "choose takes the default on an empty line and with --yes" {
	local result
	prompt_answers ''
	choose result 2 "Pick one" first second
	[ "$result" = 2 ]
	ASSUME_YES=1
	choose result 1 "Pick one" first second
	[ "$result" = 1 ]
}

@test "choose reads numbers with leading zeros as decimal" {
	local result
	prompt_answers 08 02
	choose result 1 "Pick one" first second third
	[ "$result" = 2 ]
	run ! grep -q 'value too great' "$PROMPT_OUT"
}

@test "the work directory is only deleted when this process created it" {
	WORK_DIR="$BATS_TEST_TMPDIR/not-mine"
	mkdir -p -- "$WORK_DIR"
	cleanup_work_dir
	[ -d "$BATS_TEST_TMPDIR/not-mine" ]

	WORK_DIR='' TMPDIR=$BATS_TEST_TMPDIR
	make_work_dir
	local created=$WORK_DIR
	[ -d "$created" ]
	cleanup_work_dir
	[ ! -e "$created" ]
}

@test "runtime options are not taken from the environment" {
	run env DRY_RUN=1 ASSUME_YES=1 PROMPT_IN=/etc/hostname bash -c '
		source "$1/lib/common.sh"
		echo "$DRY_RUN $ASSUME_YES $PROMPT_IN"' _ "$REPO_ROOT"
	[ "$output" = '0 0 /dev/tty' ]
}

@test "choose aborts on q (exit 4)" {
	local result
	prompt_answers q
	run choose result 1 "Pick one" first second
	[ "$status" -eq 4 ]
}
