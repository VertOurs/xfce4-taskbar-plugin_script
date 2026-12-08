#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# xfce4-docklike-installer: install the Xfce "Docklike Taskbar" panel plugin
# (xfce4-docklike-plugin) the right way for the running distribution.
#
#   1. from the distribution's configured repositories when they have it;
#   2. otherwise from a known third-party source (AUR, MLO, PPA), if the
#      user chooses it;
#   3. otherwise by building a pinned, verified upstream release.
#
# Run with --help for the options. Design notes: docs/DESIGN.md.

# Checked with POSIX syntax so that 'sh install.sh' fails with a clear message.
case ${BASH_VERSION:-} in
'' | [0-3].* | 4.[0-3].*)
	echo "error: bash 4.4 or later is required (run: bash install.sh)" >&2
	exit 3
	;;
esac

set -Eeuo pipefail
shopt -s inherit_errexit

readonly INSTALLER_VERSION='2.0.0'

INSTALLER_DIR=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd -P)
readonly INSTALLER_DIR

# shellcheck source=lib/common.sh
source "$INSTALLER_DIR/lib/common.sh"
# shellcheck source=lib/os.sh
source "$INSTALLER_DIR/lib/os.sh"
# shellcheck source=lib/plan.sh
source "$INSTALLER_DIR/lib/plan.sh"
# shellcheck source=lib/source.sh
source "$INSTALLER_DIR/lib/source.sh"

ACTION='install'

usage() {
	cat <<EOF
Usage: ${0##*/} [OPTIONS]

Install the Xfce "Docklike Taskbar" panel plugin (xfce4-docklike-plugin):
from your distribution's repositories when they have it, otherwise from a
known third-party source if you choose it, otherwise by building a pinned
and verified upstream release.

Options:
  -m, --method METHOD     auto (default), repo, third-party or source
      --plugin-version V  release to build ($(source_supported_versions); default: chosen
                          from your libraries); implies --method source
      --source-url URL    git URL to fetch the release from (default: upstream
                          GitLab); the pinned commit is verified in all cases;
                          implies --method source
      --uninstall         remove the plugin (package or source build) and
                          the files left by version 1.x
  -n, --dry-run           show what would be done, change nothing
  -y, --yes               do not ask questions: take the default answers
                          (a source build rather than a third-party source)
      --no-refresh        do not refresh the package metadata first
      --force             rebuild an existing source build, overwrite files
      --keep-work-dir     keep the temporary build directory
  -v, --verbose           print each command before running it
  -h, --help              show this help and exit
  -V, --version           show the installer version and exit

Supported: Debian, Ubuntu and derivatives; Arch and derivatives; Fedora and
RHEL rebuilds; openSUSE; Mageia; Solus; aerynOS (detected, has no Xfce).

Exit status: 0 success, 1 error, 2 usage error, 3 unsupported system,
4 aborted, 5 conflict (files in the way, or the plugin installed another
way), 130 or 143 interrupted.
EOF
}

# _need_value OPTION VALUE : options taking an argument must get one.
_need_value() {
	if [[ -z ${2:-} || $2 == -* ]]; then
		die "$EXIT_USAGE" "option $1 needs a value (see --help)"
	fi
}

parse_args() {
	local opt value source_url_given=0
	while (($#)); do
		opt=$1
		value=''
		# Accept both "--opt value" and "--opt=value".
		if [[ $opt == --*=* ]]; then
			value=${opt#*=}
			opt=${opt%%=*}
			case $opt in
			--method | --plugin-version | --source-url) ;;
			*) die "$EXIT_USAGE" "option '$opt' takes no value (see --help)" ;;
			esac
			set -- "$opt" "$value" "${@:2}"
		fi
		case $opt in
		-m | --method)
			_need_value "$opt" "${2:-}"
			METHOD=$2
			method_is_valid "$METHOD" || die "$EXIT_USAGE" "invalid method '$METHOD' (expected: ${VALID_METHODS[*]})"
			shift 2
			;;
		--plugin-version)
			_need_value "$opt" "${2:-}"
			PLUGIN_VERSION=$2
			source_release "$PLUGIN_VERSION" >/dev/null \
				|| die "$EXIT_USAGE" "unsupported --plugin-version '$PLUGIN_VERSION' (supported: $(source_supported_versions))"
			shift 2
			;;
		--source-url)
			_need_value "$opt" "${2:-}"
			SOURCE_URL=$2
			source_url_check "$SOURCE_URL"
			source_url_given=1
			shift 2
			;;
		--uninstall)
			ACTION='uninstall'
			shift
			;;
		-n | --dry-run)
			DRY_RUN=1
			shift
			;;
		-y | --yes)
			ASSUME_YES=1
			shift
			;;
		--no-refresh)
			NO_REFRESH=1
			shift
			;;
		--force)
			FORCE=1
			shift
			;;
		--keep-work-dir)
			KEEP_WORK_DIR=1
			shift
			;;
		-v | --verbose)
			VERBOSE=1
			shift
			;;
		-h | --help)
			usage
			exit "$EXIT_OK"
			;;
		-V | --version)
			printf 'xfce4-docklike-installer %s\n' "$INSTALLER_VERSION"
			exit "$EXIT_OK"
			;;
		--)
			shift
			break
			;;
		*)
			die "$EXIT_USAGE" "unknown argument '$opt' (see --help)"
			;;
		esac
	done
	if (($#)); then
		die "$EXIT_USAGE" "unexpected argument '$1' (see --help)"
	fi
	if [[ -n $PLUGIN_VERSION || $source_url_given == 1 ]]; then
		case $METHOD in
		source) ;;
		auto) METHOD=source ;;
		*) die "$EXIT_USAGE" "--plugin-version and --source-url only apply to source builds" ;;
		esac
	fi
}

# load_backend : detect the distribution and source the matching backend.
load_backend() {
	local backend rc=0
	os_load
	backend=$(os_detect_backend) || rc=$?
	case $rc in
	0) ;;
	2) die "$EXIT_UNSUPPORTED" "$OS_PRETTY_NAME is out of scope: install xfce4-docklike-plugin declaratively from nixpkgs." ;;
	*) die "$EXIT_UNSUPPORTED" "$OS_PRETTY_NAME (ID=$OS_ID) is not supported. Look for 'xfce4-docklike-plugin' in your package manager." ;;
	esac
	# shellcheck source=/dev/null
	source "$INSTALLER_DIR/lib/backends/$backend.sh"
	pm_init
	log_info "System: $OS_PRETTY_NAME (package manager: $PM_LABEL)"
}

# on_error : a command failed under 'set -e'. Exit with EXIT_ERROR rather
# than the command's own status, which could collide with the documented
# exit codes (make exits 2, which would read as a usage error).
on_error() {
	local status=$1
	log_error "aborted (a command failed with exit status $status)."
	log_debug "failed command: $2 (${3:-?}:${4:-?})"
	exit "$EXIT_ERROR"
}

main() {
	parse_args "$@"
	# DOCKLIKE_SOURCE_URL bypasses parse_args: check it before it is printed.
	source_url_check "$SOURCE_URL"
	# Installed files must be world-readable whatever the caller's umask.
	umask 022
	trap 'on_error $? "$BASH_COMMAND" "${BASH_SOURCE[0]##*/}" "$LINENO"' ERR
	trap cleanup_work_dir EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM

	require_commands awk sed grep sort mktemp readlink uname
	load_backend
	if ((DRY_RUN)); then
		log_info "Dry run: no change will be made."
	fi
	case $ACTION in
	install) do_install ;;
	uninstall) do_uninstall ;;
	esac
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
	main "$@"
fi
