# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Loaded by every .bats file (load test_helper): paths, library loading and
# command stubs.

# 'run !' (expected failure) needs bats 1.5.
bats_require_minimum_version 1.5.0

REPO_ROOT=$(cd -- "$BATS_TEST_DIRNAME/../.." && pwd -P)
FIXTURES="$BATS_TEST_DIRNAME/fixtures"

# load_installer [BACKEND] : source the libraries as install.sh does, then
# optionally one backend. install.sh's shell options are not applied: bats
# manages errexit itself.
load_installer() {
	# shellcheck disable=SC2034 # recorded by source_save_state
	INSTALLER_VERSION='test'
	# shellcheck source=../../lib/common.sh
	source "$REPO_ROOT/lib/common.sh"
	# shellcheck source=../../lib/os.sh
	source "$REPO_ROOT/lib/os.sh"
	# shellcheck source=../../lib/plan.sh
	source "$REPO_ROOT/lib/plan.sh"
	# shellcheck source=../../lib/source.sh
	source "$REPO_ROOT/lib/source.sh"
	if [[ -n ${1:-} ]]; then
		# shellcheck source=/dev/null
		source "$REPO_ROOT/lib/backends/$1.sh"
	fi
}

# use_os FIXTURE : load an os-release fixture into the OS_* variables.
use_os() {
	OS_RELEASE_FILE="$FIXTURES/os-release/$1"
	os_load
}

# stub_command NAME SCRIPT : put an executable NAME, running the shell
# SCRIPT, first in PATH. Used for tests that run install.sh as a process.
stub_command() {
	local dir="$BATS_TEST_TMPDIR/bin"
	mkdir -p -- "$dir"
	printf '#!/usr/bin/env bash\n%s\n' "$2" >"$dir/$1"
	chmod +x -- "$dir/$1"
	case :$PATH: in
	*":$dir:"*) ;;
	*) PATH="$dir:$PATH" ;;
	esac
}

# prompt_answers LINE... : answers read by confirm and choose.
prompt_answers() {
	PROMPT_IN="$BATS_TEST_TMPDIR/prompt-in"
	PROMPT_OUT="$BATS_TEST_TMPDIR/prompt-out"
	printf '%s\n' "$@" >"$PROMPT_IN"
	: >"$PROMPT_OUT"
}
