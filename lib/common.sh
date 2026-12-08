# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Shared helpers: logging, dry-run aware command execution, privilege
# escalation, prompts and version comparison.
#
# This file is sourced by install.sh and by the test suite; it must not run
# anything at load time besides defining variables and functions.

# Exit codes, documented in README.md.
# shellcheck disable=SC2034 # used by the other modules
readonly EXIT_OK=0 EXIT_ERROR=1 EXIT_USAGE=2 EXIT_UNSUPPORTED=3 EXIT_ABORTED=4 EXIT_CONFLICT=5

# Runtime options, set from the command line only: a tool that runs
# commands as root must not take its behaviour from inherited variables.
DRY_RUN=0
ASSUME_YES=0
VERBOSE=0
KEEP_WORK_DIR=0

# Where interactive questions are read from and written to. Tests point
# these at regular files after sourcing this file.
PROMPT_IN=/dev/tty
PROMPT_OUT=/dev/tty

# Command prefix used to run something as root: empty when already root,
# otherwise (sudo) or (doas). Filled by setup_privileges.
ROOT_CMD=()

# Temporary directory for this run, created on demand by make_work_dir.
# WORK_DIR_CREATED says that this process created it, and so may delete it.
WORK_DIR=''
WORK_DIR_CREATED=0

# ---------------------------------------------------------------------------
# Logging. Human-oriented output goes to stderr so that stdout stays usable
# for --help and --version.
# ---------------------------------------------------------------------------

if [[ -t 2 && -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]]; then
	_C_RESET=$'\e[0m' _C_BOLD=$'\e[1m' _C_DIM=$'\e[2m'
	_C_RED=$'\e[31m' _C_YELLOW=$'\e[33m' _C_BLUE=$'\e[34m'
else
	_C_RESET='' _C_BOLD='' _C_DIM='' _C_RED='' _C_YELLOW='' _C_BLUE=''
fi

log_info() { printf '%s==>%s %s\n' "${_C_BLUE}${_C_BOLD}" "$_C_RESET" "$*" >&2; }
log_warn() { printf '%swarning:%s %s\n' "${_C_YELLOW}${_C_BOLD}" "$_C_RESET" "$*" >&2; }
log_error() { printf '%serror:%s %s\n' "${_C_RED}${_C_BOLD}" "$_C_RESET" "$*" >&2; }
log_plain() { printf '%s\n' "$*" >&2; }

log_debug() {
	if ((VERBOSE)); then
		printf '%s%s%s\n' "$_C_DIM" "$*" "$_C_RESET" >&2
	fi
	return 0
}

# die [EXIT_CODE] MESSAGE...
die() {
	local code=$EXIT_ERROR
	if [[ $# -gt 1 && $1 =~ ^[0-9]+$ ]]; then
		code=$1
		shift
	fi
	log_error "$*"
	exit "$code"
}

# ---------------------------------------------------------------------------
# Command execution.
# ---------------------------------------------------------------------------

# quote_cmd ARG... : print a shell-safe, copy-pasteable rendering of a command.
quote_cmd() {
	local out
	printf -v out '%q ' "$@"
	printf '%s' "${out% }"
}

_print_dry_run() {
	printf '%s[dry-run]%s %s\n' "$_C_DIM" "$_C_RESET" "$*" >&2
}

# run_cmd CMD... : execute a command, or only print it in dry-run mode.
# (Not named "run": that name belongs to bats, the test framework.)
run_cmd() {
	if ((DRY_RUN)); then
		_print_dry_run "$(quote_cmd "$@")"
		return 0
	fi
	log_debug "+ $(quote_cmd "$@")"
	local status=0
	"$@" || status=$?
	if ((status)); then
		log_error "command failed (exit status $status): $(quote_cmd "$@")"
	fi
	return "$status"
}

# run_root CMD... : same as run_cmd, with root privileges.
run_root() {
	run_cmd "${ROOT_CMD[@]}" "$@"
}

# run_in DIR CMD... : run a command from inside DIR without changing the
# caller's working directory.
run_in() {
	local dir=$1
	shift
	if ((DRY_RUN)); then
		_print_dry_run "(cd $(quote_cmd "$dir") && $(quote_cmd "$@"))"
		return 0
	fi
	log_debug "+ (cd $(quote_cmd "$dir") && $(quote_cmd "$@"))"
	local status=0
	(cd -- "$dir" && "$@") || status=$?
	if ((status)); then
		log_error "command failed (exit status $status) in $dir: $(quote_cmd "$@")"
	fi
	return "$status"
}

# require_commands NAME... : fail early with a clear message when a tool
# the script relies on is missing.
require_commands() {
	local cmd missing=()
	for cmd in "$@"; do
		command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
	done
	if ((${#missing[@]})); then
		die "$EXIT_UNSUPPORTED" "required command(s) not found: ${missing[*]}"
	fi
}

# setup_privileges : choose how to become root and validate it once, so
# that the password prompt happens up front and not in the middle of a build.
setup_privileges() {
	if ((EUID == 0)); then
		ROOT_CMD=()
		return 0
	fi
	if command -v sudo >/dev/null 2>&1; then
		ROOT_CMD=(sudo)
	elif command -v doas >/dev/null 2>&1; then
		ROOT_CMD=(doas)
	elif ((DRY_RUN)); then
		log_warn "neither sudo nor doas was found: the real run will have to be started as root."
		ROOT_CMD=()
		return 0
	else
		die "$EXIT_UNSUPPORTED" "root privileges are required: install sudo or doas, or run this script as root"
	fi
	if ((DRY_RUN)); then
		return 0
	fi
	log_info "Administrator privileges are needed to install packages ($(quote_cmd "${ROOT_CMD[@]}"))."
	"${ROOT_CMD[@]}" true || die "could not obtain root privileges with ${ROOT_CMD[0]}"
}

# ---------------------------------------------------------------------------
# Temporary directory.
# ---------------------------------------------------------------------------

make_work_dir() {
	if [[ -n $WORK_DIR ]]; then
		return 0
	fi
	if ((DRY_RUN)); then
		# Nothing is written in dry-run mode: show a placeholder, which
		# cleanup_work_dir will not touch (WORK_DIR_CREATED stays 0).
		WORK_DIR="${TMPDIR:-/tmp}/xfce4-docklike-installer.XXXXXXXX"
		return 0
	fi
	# mktemp -d creates a fresh 0700 directory: no predictable path in /tmp.
	WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/xfce4-docklike-installer.XXXXXXXX")
	WORK_DIR_CREATED=1
	log_debug "work directory: $WORK_DIR"
}

# cleanup_work_dir : delete the work directory, only if this process
# created it.
cleanup_work_dir() {
	if ((!WORK_DIR_CREATED)) || [[ ! -d $WORK_DIR ]]; then
		return 0
	fi
	if ((KEEP_WORK_DIR)); then
		log_info "Work directory kept: $WORK_DIR"
		return 0
	fi
	rm -rf -- "$WORK_DIR"
}

# ---------------------------------------------------------------------------
# Prompts.
# ---------------------------------------------------------------------------

can_prompt() {
	{ : <"$PROMPT_IN" && : >>"$PROMPT_OUT"; } 2>/dev/null
}

# confirm QUESTION [DEFAULT] : yes/no question. DEFAULT is y or n (n by
# default). With --yes, and in dry-run mode where nothing changes, the answer
# is yes without asking.
confirm() {
	local question=$1 default=${2:-n} hint reply
	if ((ASSUME_YES || DRY_RUN)); then
		return 0
	fi
	can_prompt || die "$EXIT_ABORTED" "cannot ask \"$question\" without a terminal; re-run with --yes to accept"
	hint='[y/N]'
	[[ $default == y ]] && hint='[Y/n]'
	printf '%s %s ' "$question" "$hint" >>"$PROMPT_OUT"
	IFS= read -r reply <"$PROMPT_IN" || reply=''
	reply=${reply:-$default}
	[[ $reply =~ ^[Yy]([Ee][Ss])?$ ]]
}

# choose RESULT_VAR DEFAULT QUESTION OPTION... : numbered menu. Stores the
# 1-based index of the chosen option in RESULT_VAR. With --yes, and in
# dry-run mode, DEFAULT is chosen without asking.
choose() {
	local -n _choice=$1
	local default=$2 question=$3
	shift 3
	local -a options=("$@")
	local i reply in_fd
	if ((ASSUME_YES || DRY_RUN)); then
		_choice=$default
		local why='--yes'
		((DRY_RUN)) && why='dry-run'
		log_info "$question -> ${options[default - 1]} ($why)"
		return 0
	fi
	can_prompt || die "$EXIT_ABORTED" "cannot ask \"$question\" without a terminal; use --method or --yes"
	{
		printf '%s\n' "$question"
		for i in "${!options[@]}"; do
			printf '  %d) %s\n' "$((i + 1))" "${options[i]}"
		done
		printf '  q) Quit\n'
	} >>"$PROMPT_OUT"
	# Opened once, so that each new attempt reads the next line (reopening
	# a regular file would read its first line again).
	exec {in_fd}<"$PROMPT_IN"
	while true; do
		printf 'Choice [%s]: ' "$default" >>"$PROMPT_OUT"
		IFS= read -r reply <&"$in_fd" || die "$EXIT_ABORTED" "no answer, aborting"
		reply=${reply:-$default}
		if [[ $reply == [qQ] ]]; then
			die "$EXIT_ABORTED" "aborted by user"
		fi
		# 10#: "08" is eight, not an invalid octal number.
		if [[ $reply =~ ^[0-9]{1,3}$ ]] && ((10#$reply >= 1 && 10#$reply <= ${#options[@]})); then
			exec {in_fd}<&-
			_choice=$((10#$reply))
			return 0
		fi
		printf 'Please answer a number between 1 and %d, or q.\n' "${#options[@]}" >>"$PROMPT_OUT"
	done
}

# ---------------------------------------------------------------------------
# Versions.
# ---------------------------------------------------------------------------

# version_normalize VERSION : reduce a distribution version string to the
# upstream part: drop the epoch ("1:"), the packaging revision ("-1build1")
# and Debian-style repack suffixes ("+dfsg").
version_normalize() {
	local v=$1
	v=${v#*:}
	v=${v%%-*}
	v=${v%%+*}
	printf '%s\n' "$v"
}

# version_ge A B : true when version A >= version B.
version_ge() {
	# "B then A" is already in order exactly when B <= A.
	printf '%s\n%s\n' "$2" "$1" | LC_ALL=C sort -V -C
}
