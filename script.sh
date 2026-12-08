#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Entry point of version 1.x, kept so that existing instructions keep
# working: use install.sh.
echo "warning: script.sh is deprecated; use install.sh (same options)." >&2
exec bash "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/install.sh" "$@"
