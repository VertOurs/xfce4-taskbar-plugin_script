# shellcheck shell=bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Decision logic: choose between the distribution repositories, a known
# third-party source and a source build, then run the install or uninstall.

readonly PLUGIN_PACKAGE='xfce4-docklike-plugin'
# Package names that provide the plugin. Backends may append (pacman adds
# the AUR -git package).
PLUGIN_PACKAGES=("$PLUGIN_PACKAGE")

METHOD='auto' # auto | repo | third-party | source
NO_REFRESH=0
PLAN_METHOD=''       # result of plan_resolve_method
INSTALLED_PACKAGE='' # result of plugin_installed_package
NOT_FOUND_HINT_SHOWN=0

readonly -a VALID_METHODS=(auto repo third-party source)

method_is_valid() {
	local m
	for m in "${VALID_METHODS[@]}"; do
		[[ $1 == "$m" ]] && return 0
	done
	return 1
}

# plugin_installed_package : true when a package providing the plugin is
# installed; sets INSTALLED_PACKAGE.
plugin_installed_package() {
	local p
	INSTALLED_PACKAGE=''
	for p in "${PLUGIN_PACKAGES[@]}"; do
		if pm_installed "$p"; then
			INSTALLED_PACKAGE=$p
			return 0
		fi
	done
	return 1
}

# _print_not_found_hint : the backend's advice when the plugin is not
# packaged (enable EPEL, no Xfce on aerynOS...), printed once per run.
_print_not_found_hint() {
	if ((NOT_FOUND_HINT_SHOWN)); then
		return 0
	fi
	NOT_FOUND_HINT_SHOWN=1
	if declare -F pm_not_found_hint >/dev/null; then
		pm_not_found_hint >&2
	fi
}

# plan_resolve_method : set PLAN_METHOD from METHOD and what the system
# offers. Order: configured repositories, then a known third-party source
# (the user chooses), then a source build.
# plugin_repo_version : true when the configured repositories provide the
# plugin, whose version it puts in PLUGIN_REPO_VERSION. pm_query fails with
# 1 when the package is absent and 2 or more when it could not tell (a
# repository could not be read): that stops the installer instead of
# building from source a plugin the distribution may well package.
PLUGIN_REPO_VERSION=''
plugin_repo_version() {
	local status=0
	PLUGIN_REPO_VERSION=$(pm_query "$PLUGIN_PACKAGE") || status=$?
	case $status in
	0) return 0 ;;
	1) return 1 ;;
	*) die "could not find out whether your repositories provide $PLUGIN_PACKAGE: $PM_LABEL failed (a repository may be unreachable). Fix that and run this again, or choose --method source." ;;
	esac
}

plan_resolve_method() {
	local version choice
	PLAN_METHOD=''

	if [[ $METHOD == auto || $METHOD == repo ]]; then
		if plugin_repo_version; then
			version=$PLUGIN_REPO_VERSION
			log_info "$PLUGIN_PACKAGE $version is available from your configured repositories."
			PLAN_METHOD=repo
			return 0
		fi
		log_info "$PLUGIN_PACKAGE is not available from your configured repositories."
		if [[ $METHOD == repo ]]; then
			_print_not_found_hint
			die "$EXIT_UNSUPPORTED" "--method repo: there is nothing to install from the repositories"
		fi
	fi

	if [[ $METHOD == auto || $METHOD == third-party ]] && pm_third_party >/dev/null; then
		log_plain ''
		tp_describe >&2
		log_plain ''
		if [[ $METHOD == third-party ]]; then
			PLAN_METHOD=third-party
			return 0
		fi
		# The safer option (no new trust root) is the default, and the
		# answer used with --yes.
		choose choice 2 "How do you want to install $PLUGIN_PACKAGE?" \
			"From the third-party source described above" \
			"Build a pinned upstream release from source"
		if ((choice == 1)); then
			PLAN_METHOD=third-party
		else
			PLAN_METHOD=source
		fi
		return 0
	fi

	if [[ $METHOD == third-party ]]; then
		die "$EXIT_UNSUPPORTED" "no known third-party source provides $PLUGIN_PACKAGE for $OS_PRETTY_NAME"
	fi
	if [[ $METHOD == auto ]]; then
		_print_not_found_hint
	fi
	PLAN_METHOD=source
}

post_install_message() {
	log_plain ''
	if ((DRY_RUN)); then
		log_info "Dry run finished: nothing was changed."
		return 0
	fi
	log_info "Done. To use the plugin:"
	log_plain "    1. Restart the panel:  xfce4-panel --restart"
	log_plain "    2. Right-click the panel > Panel > Add New Items, then add \"Docklike Taskbar\"."
}

# _legacy_files : files left by version 1.x that neither a package nor the
# current manifest owns (only the APT backend knows them: 1.x was Debian-only).
_legacy_files() {
	local f
	declare -F pm_legacy_files >/dev/null || return 0
	while IFS= read -r f; do
		if [[ -r "$STATE_DIR/manifest.txt" ]] && grep -qxF -- "$f" "$STATE_DIR/manifest.txt"; then
			continue
		fi
		printf '%s\n' "$f"
	done < <(pm_legacy_files)
}

# _handle_existing_source_build : deal with a previous source build. Sets
# INSTALL_DONE=1 when nothing more has to be done, REBUILD_SOURCE=1 when the
# source build must be redone (whatever the repositories offer). It never
# returns non-zero, so that it is not called from a condition, where 'set -e'
# would be ignored for everything it runs.
INSTALL_DONE=0
REBUILD_SOURCE=0
_handle_existing_source_build() {
	local installed version
	source_is_installed || return 0
	installed=$(source_state_get version) || installed='unknown'

	if ! source_is_complete; then
		if [[ $METHOD == repo || $METHOD == third-party ]]; then
			die "$EXIT_CONFLICT" "an interrupted source build of release $installed is present: remove it first with --uninstall"
		fi
		log_warn "the source build of release $installed was interrupted: building again."
		REBUILD_SOURCE=1
		return 0
	fi

	if [[ $METHOD == auto ]] && version=$(pm_query "$PLUGIN_PACKAGE"); then
		log_info "Release $installed is installed from source, and $PLUGIN_PACKAGE $version is now available from your repositories."
		if confirm "Replace the source build with the distribution package (recommended)?" y; then
			source_uninstall
			pm_install "$PLUGIN_PACKAGE"
			post_install_message
			INSTALL_DONE=1
			return 0
		fi
	fi
	if [[ $METHOD == repo || $METHOD == third-party ]]; then
		die "$EXIT_CONFLICT" "release $installed is installed from source: remove it first with --uninstall"
	fi
	if ((FORCE)) || [[ -n $PLUGIN_VERSION && $PLUGIN_VERSION != "$installed" ]]; then
		log_info "Rebuilding over the source build of release $installed."
		REBUILD_SOURCE=1
		return 0
	fi
	if ! source_module_present; then
		log_warn "the source build of release $installed is recorded, but its module is no longer on disk: building again."
		REBUILD_SOURCE=1
		return 0
	fi
	log_info "Release $installed is already installed from source (manifest: $STATE_DIR/manifest.txt). Nothing to do."
	log_info "Use --force to rebuild it, or --uninstall to remove it."
	INSTALL_DONE=1
}

do_install() {
	local -a legacy=()

	if plugin_installed_package; then
		if [[ $METHOD == source ]]; then
			die "$EXIT_CONFLICT" "$INSTALLED_PACKAGE is installed as a package: remove it (--uninstall) before building from source"
		fi
		log_info "$INSTALLED_PACKAGE is already installed by your package manager. Nothing to do."
		if [[ $INSTALLED_PACKAGE == "$PLUGIN_PACKAGE" ]]; then
			log_info "It is updated with the rest of the system; use --uninstall to remove it."
		else
			# The AUR package: a system upgrade does not rebuild it.
			log_info "System upgrades do not update it: rebuild it with your AUR helper (or makepkg) for a newer version; use --uninstall to remove it."
		fi
		return 0
	fi

	mapfile -t legacy < <(_legacy_files)
	if ((${#legacy[@]})); then
		log_warn "files from version 1.x of this script were found (not managed by any package):"
		printf '    %s\n' "${legacy[@]}" >&2
		log_warn "they are ignored by the panel; run '$0 --uninstall' to remove them."
	fi

	if ! command -v xfce4-panel >/dev/null 2>&1; then
		log_warn "xfce4-panel was not found: the plugin only works inside the Xfce panel."
	fi

	setup_privileges
	if ((!NO_REFRESH)) && ! pm_refresh; then
		die "could not refresh the package metadata (see the errors above). Fix or disable the failing repository, or run again with --no-refresh."
	fi

	_handle_existing_source_build
	if ((INSTALL_DONE)); then
		return 0
	fi

	if ((REBUILD_SOURCE)); then
		PLAN_METHOD=source
	else
		plan_resolve_method
	fi
	case $PLAN_METHOD in
	repo)
		pm_install "$PLUGIN_PACKAGE"
		;;
	third-party)
		# tp_install checks each step itself: 'set -e' does not apply to a
		# function called from a condition.
		if ! tp_install; then
			log_warn "installation from the third-party source failed."
			confirm "Build a pinned upstream release from source instead?" y \
				|| die "$EXIT_ABORTED" "nothing was installed"
			source_install
		fi
		;;
	source)
		if [[ $METHOD == source ]] && pm_query "$PLUGIN_PACKAGE" >/dev/null; then
			log_warn "$PLUGIN_PACKAGE is available from your repositories; a source build gets no security updates."
		fi
		source_install
		;;
	esac
	post_install_message
}

do_uninstall() {
	local did=0 hint
	local -a legacy=()

	if plugin_installed_package; then
		setup_privileges
		log_info "Removing the package $INSTALLED_PACKAGE"
		pm_remove "$INSTALLED_PACKAGE"
		did=1
		if pm_third_party >/dev/null && declare -F tp_removal_hint >/dev/null; then
			hint=$(tp_removal_hint)
			if [[ -n $hint ]]; then
				log_info "If you added a third-party source for it, you can remove it with: $hint"
			fi
		fi
	fi

	if source_is_installed; then
		setup_privileges
		source_uninstall
		did=1
	fi

	mapfile -t legacy < <(_legacy_files)
	if ((${#legacy[@]})); then
		log_info "Files left by version 1.x of this script:"
		printf '    %s\n' "${legacy[@]}" >&2
		if confirm "Remove them?" y; then
			setup_privileges
			run_root rm -f -- "${legacy[@]}"
			did=1
		fi
	fi

	if ((!did)); then
		log_info "Nothing to remove: $PLUGIN_PACKAGE is not installed by your package manager or by this script."
		return 0
	fi
	log_info "Done. Restart the panel to unload the plugin: xfce4-panel --restart"
}
