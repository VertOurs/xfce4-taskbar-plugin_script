# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Operating system detection from os-release(5).

OS_ID=''
OS_ID_LIKE=''
OS_VERSION_ID=''
OS_VERSION_CODENAME=''
OS_UBUNTU_CODENAME=''
OS_PRETTY_NAME=''

# Read this file instead of the standard locations. Only meant for tests;
# it is data that is parsed, so it changes the detection and nothing else.
OS_RELEASE_FILE=${DOCKLIKE_OS_RELEASE_FILE:-}

# os_release_path : print the os-release file to read.
os_release_path() {
	local candidate
	for candidate in "$OS_RELEASE_FILE" /etc/os-release /usr/lib/os-release; do
		if [[ -n $candidate && -r $candidate ]]; then
			printf '%s\n' "$candidate"
			return 0
		fi
	done
	return 1
}

# os_load : fill the OS_* variables. The file is parsed, never sourced: it
# is data, and sourcing would execute whatever it contains.
os_load() {
	local file key value
	OS_ID='' OS_ID_LIKE='' OS_VERSION_ID='' OS_VERSION_CODENAME='' OS_UBUNTU_CODENAME='' OS_PRETTY_NAME=''
	file=$(os_release_path) || die "$EXIT_UNSUPPORTED" "cannot identify the distribution: no os-release file found"
	# shellcheck disable=SC2034 # the OS_* variables are read by the backends
	while IFS='=' read -r key value || [[ -n $key ]]; do
		[[ $key =~ ^[A-Z][A-Z0-9_]*$ ]] || continue
		value=${value%$'\r'}
		if [[ ${#value} -ge 2 && ($value == \"*\" || $value == \'*\') ]]; then
			value=${value:1:${#value}-2}
		fi
		case $key in
		ID) OS_ID=${value,,} ;;
		ID_LIKE) OS_ID_LIKE=${value,,} ;;
		VERSION_ID) OS_VERSION_ID=$value ;;
		VERSION_CODENAME) OS_VERSION_CODENAME=$value ;;
		UBUNTU_CODENAME) OS_UBUNTU_CODENAME=$value ;;
		PRETTY_NAME) OS_PRETTY_NAME=$value ;;
		esac
	done <"$file"
	[[ -n $OS_ID ]] || die "$EXIT_UNSUPPORTED" "cannot identify the distribution: no ID in $file"
	OS_PRETTY_NAME=${OS_PRETTY_NAME:-$OS_ID ${OS_VERSION_ID}}
}

# os_detect_backend : print the package backend for the loaded system
# (apt, pacman, dnf, zypper, urpmi, eopkg or moss). Returns 1 when the
# distribution is not supported, 2 when it is explicitly out of scope.
os_detect_backend() {
	# The exact ID is checked first: Mageia declares ID_LIKE="mandriva fedora"
	# but uses urpmi, not dnf.
	case $OS_ID in
	mageia)
		echo urpmi
		return 0
		;;
	solus)
		echo eopkg
		return 0
		;;
	aerynos | serpentos)
		echo moss
		return 0
		;;
	debian | ubuntu)
		echo apt
		return 0
		;;
	arch)
		echo pacman
		return 0
		;;
	fedora)
		echo dnf
		return 0
		;;
	opensuse* | sles | sled)
		echo zypper
		return 0
		;;
	nixos)
		return 2
		;;
	esac

	local like=" $OS_ID_LIKE "
	case $like in
	*" debian "* | *" ubuntu "*) echo apt ;;
	*" arch "*) echo pacman ;;
	*" suse "* | *" opensuse "*) echo zypper ;;
	*" fedora "* | *" rhel "* | *" centos "*) echo dnf ;;
	*) return 1 ;;
	esac
}

# os_arch : machine architecture as reported by the kernel.
os_arch() {
	uname -m
}
