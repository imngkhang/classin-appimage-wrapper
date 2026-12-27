#!/bin/sh

# Copyright (C) 2026 imngkhang and laishulu
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, version 3 of the License.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.fsf.org/licenses/>.
#
# Run a command inside a throwaway Flatpak sandbox, with this repository
# exposed read-only at its host path. With no command, run the HiDPI scaling
# test suite. This checks the scaling helper in a Flatpak-like environment
# (private XDG_RUNTIME_DIR, no host hyprctl or host Python packages).
#
# Usage: tests/run-in-flatpak.sh [command [args...]]
#
# Environment:
#   CLASSIN_FLATPAK_RUNTIME          SDK ref (default org.freedesktop.Sdk)
#   CLASSIN_FLATPAK_RUNTIME_VERSION  runtime branch (default 25.08)
#   CLASSIN_FLATPAK_PLATFORM         platform ref (default org.freedesktop.Platform)

set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
runtime="${CLASSIN_FLATPAK_RUNTIME:-org.freedesktop.Sdk}"
version="${CLASSIN_FLATPAK_RUNTIME_VERSION:-25.08}"
platform="${CLASSIN_FLATPAK_PLATFORM:-org.freedesktop.Platform}"

if ! command -v flatpak >/dev/null 2>&1; then
    echo "Error: flatpak is not installed." >&2
    exit 1
fi

if ! flatpak info "$runtime//$version" >/dev/null 2>&1; then
    echo "Error: Flatpak runtime $runtime//$version is not installed." >&2
    echo "Install it with: flatpak install flathub $runtime//$version" >&2
    exit 1
fi

build_dir=$(mktemp -d "${TMPDIR:-/tmp}/classin-flatpak-test.XXXXXX")
cleanup() {
    rm -rf "$build_dir"
}
trap cleanup EXIT HUP INT TERM

flatpak build-init "$build_dir" org.classin.ScalingTest "$runtime" "$platform" "$version"

if [ "$#" -eq 0 ]; then
    set -- sh "$repo_dir/tests/classin-scaling-test.sh"
fi

flatpak build --filesystem="$repo_dir:ro" "$build_dir" "$@"
