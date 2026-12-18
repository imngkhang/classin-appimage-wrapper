#!/usr/bin/env bash

# This file is part of the ClassIn AppImage wrapper.
# Licensed under the GNU General Public License v3.0 only; see LICENSE.GPL3.
#
# Build the LD_PRELOAD guard that makes ClassIn exit cleanly when CEF delivers
# paint callbacks after QApplication has already been destroyed.
#
# Usage: build_exit_guard.sh <appdir>

set -euo pipefail

APPDIR="${1:?Usage: $0 <appdir>}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIB_DIR="${APPDIR}/lib"

for cmd in cc readelf; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: Required command '$cmd' is not installed." >&2
    exit 1
  fi
done

if [[ ! -d "$APPDIR" ]]; then
  echo "Error: AppDir '$APPDIR' not found." >&2
  exit 1
fi

# The shutdown guard interposes two Qt symbols. Verify that the bundled Qt
# still exports them with the expected symbol version so a future Qt upgrade
# fails the build instead of silently disabling the workaround.
QT_CORE_LIB="${LIB_DIR}/libQt5Core.so.5"
if [[ ! -e "$QT_CORE_LIB" ]]; then
  echo "Error: Bundled libQt5Core.so.5 not found; cannot verify the shutdown guard." >&2
  exit 1
fi
QT_SYMBOLS="$(LC_ALL=C readelf -W --dyn-syms "$QT_CORE_LIB" 2>/dev/null || true)"
for symbol in \
  _ZNK7QObject6threadEv \
  _ZN11QMetaObject16invokeMethodImplEP7QObjectPN9QtPrivate15QSlotObjectBaseEN2Qt14ConnectionTypeEPv; do
  if ! grep -Fq "${symbol}@@Qt_5" <<< "$QT_SYMBOLS"; then
    echo "Error: ${symbol}@@Qt_5 was not found in ${QT_CORE_LIB}." >&2
    echo "Error: The Qt version or ABI changed; review the shutdown guard in guard/classin_exit_guard.c." >&2
    exit 1
  fi
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "Building ClassIn shutdown guard..."
cc -shared -fPIC -O2 -o "${TMP_DIR}/libClassInExitGuard.so" \
  "${SCRIPT_DIR}/../guard/classin_exit_guard.c" -ldl
# Drop compiler-injected run paths when patchelf is available. The guard does
# not load libraries by path, so it needs no run path of its own.
if command -v patchelf >/dev/null 2>&1; then
  patchelf --remove-rpath "${TMP_DIR}/libClassInExitGuard.so"
fi
install -m 0755 "${TMP_DIR}/libClassInExitGuard.so" "${LIB_DIR}/libClassInExitGuard.so"
