#!/usr/bin/env bash

# This file is part of the ClassIn AppImage wrapper.
# Licensed under the GNU General Public License v3.0 only; see LICENSE.GPL3.
#
# Bundle the fcitx5 Qt5 platform input context plugin and its D-Bus addons
# library so ClassIn's bundled Qt (xcb) accepts text input from fcitx5.
# ClassIn unsets QT_PLUGIN_PATH during startup, so it can only load input
# method plugins that are shipped inside the AppDir.
#
# Usage: bundle_fcitx5_qt.sh <arch> <appdir> [sources/fcitx5-qt.json]

set -euo pipefail

ARCH="${1:?Usage: $0 <arch> <appdir> [sources/fcitx5-qt.json]}"
APPDIR="${2:?Usage: $0 <arch> <appdir> [sources/fcitx5-qt.json]}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="${3:-${SCRIPT_DIR}/../sources/fcitx5-qt.json}"
LIB_DIR="${APPDIR}/lib"
PLUGIN_DIR="${APPDIR}/plugins/platforminputcontexts"

for cmd in jq wget ar tar sha256sum patchelf; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: Required command '$cmd' is not installed." >&2
    exit 1
  fi
done

if [[ ! -d "$APPDIR" ]]; then
  echo "Error: AppDir '$APPDIR' not found." >&2
  exit 1
fi

if [[ ! -f "$MANIFEST" ]]; then
  echo "Error: fcitx5-qt manifest '$MANIFEST' not found." >&2
  exit 1
fi

mapfile -t PACKAGES < <(jq -r --arg arch "$ARCH" \
  '.architectures[$arch][] | [.name, .url, .sha256] | @tsv' "$MANIFEST")
if [[ ${#PACKAGES[@]} -eq 0 ]]; then
  echo "Error: No fcitx5-qt packages defined for architecture '$ARCH' in '$MANIFEST'." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

plugin_src=""
addon_src=""
index=0
for entry in "${PACKAGES[@]}"; do
  IFS=$'\t' read -r name url expected_sha256 <<< "$entry"
  index=$((index + 1))
  deb_file="${TMP_DIR}/${index}-${name}.deb"

  echo "Downloading ${name}..."
  downloaded=0
  for attempt in 1 2 3; do
    if wget -q -O "$deb_file" "$url"; then
      downloaded=1
      break
    fi
    echo "Warning: Download of ${name} failed (attempt ${attempt}/3)." >&2
    sleep 2
  done
  if [[ "$downloaded" -ne 1 ]]; then
    echo "Error: Could not download ${name} from ${url}." >&2
    exit 1
  fi

  actual_sha256="$(sha256sum "$deb_file" | awk '{print $1}')"
  if [[ "$actual_sha256" != "$expected_sha256" ]]; then
    echo "Error: SHA256 mismatch for ${name}." >&2
    echo "Expected: ${expected_sha256}" >&2
    echo "Got:      ${actual_sha256}" >&2
    exit 1
  fi

  pkg_dir="${TMP_DIR}/pkg-${index}"
  mkdir -p "$pkg_dir"
  (
    cd "$pkg_dir"
    ar x "$deb_file"
  )

  data_tar="$(find "$pkg_dir" -maxdepth 1 -name 'data.tar.*' -print -quit)"
  if [[ -z "$data_tar" ]]; then
    echo "Error: No data archive found in ${name}." >&2
    exit 1
  fi

  case "$data_tar" in
    *.xz) tar -xJf "$data_tar" -C "$pkg_dir" ;;
    *.zst) tar --zstd -xf "$data_tar" -C "$pkg_dir" ;;
    *.gz) tar -xzf "$data_tar" -C "$pkg_dir" ;;
    *.bz2) tar -xjf "$data_tar" -C "$pkg_dir" ;;
    *)
      echo "Error: Unsupported data archive in ${name}: ${data_tar}" >&2
      exit 1
      ;;
  esac

  if [[ -z "$plugin_src" ]]; then
    plugin_src="$(find "$pkg_dir" -type f \
      -name 'libfcitx5platforminputcontextplugin.so' -print -quit 2>/dev/null || true)"
  fi
  if [[ -z "$addon_src" ]]; then
    addon_src="$(find "$pkg_dir" -type f \
      -name 'libFcitx5Qt5DBusAddons.so.5.*' -print -quit 2>/dev/null || true)"
  fi
done

if [[ -z "$plugin_src" || -z "$addon_src" ]]; then
  echo "Error: fcitx5-qt packages did not contain the input context plugin and D-Bus addons library." >&2
  exit 1
fi

mkdir -p "$PLUGIN_DIR" "$LIB_DIR"

# ClassIn's bundled fcitx4 plugin also registers the "fcitx" key. Qt maps an
# input context key to the first plugin in name order, so make the fcitx4
# plugin sort before the fcitx5 plugin: "fcitx" keeps selecting the bundled
# fcitx4 plugin while "fcitx5" selects the new plugin.
fcitx4_plugin="${PLUGIN_DIR}/libfcitxplatforminputcontextplugin.so"
if [[ -f "$fcitx4_plugin" ]]; then
  mv -f "$fcitx4_plugin" "${PLUGIN_DIR}/libfcitx4platforminputcontextplugin.so"
fi

plugin_dest="${PLUGIN_DIR}/libfcitx5platforminputcontextplugin.so"
addon_name="$(basename "$addon_src")"
addon_dest="${LIB_DIR}/${addon_name}"

cp -f "$plugin_src" "$plugin_dest"
chmod 0755 "$plugin_dest"
cp -f "$addon_src" "$addon_dest"
chmod 0755 "$addon_dest"
ln -sfn "$addon_name" "${LIB_DIR}/libFcitx5Qt5DBusAddons.so.1"

patchelf --force-rpath --set-rpath '$ORIGIN:$ORIGIN/../../lib' "$plugin_dest"
patchelf --force-rpath --set-rpath '$ORIGIN' "$addon_dest"

if ! patchelf --print-needed "$plugin_dest" | grep -qx 'libFcitx5Qt5DBusAddons.so.1'; then
  echo "Error: Bundled fcitx5 input context plugin does not depend on the bundled D-Bus addons library." >&2
  exit 1
fi

# Binary distributions must ship the BSD-3-Clause notice for the bundled
# fcitx5-qt plugin and addons library.
if [[ ! -f "${SCRIPT_DIR}/../LICENSE.BSD3-fcitx5-qt" ]]; then
  echo "Error: LICENSE.BSD3-fcitx5-qt not found." >&2
  exit 1
fi
license_dir="${APPDIR}/usr/share/licenses/fcitx5-qt"
mkdir -p "$license_dir"
cp -f "${SCRIPT_DIR}/../LICENSE.BSD3-fcitx5-qt" "${license_dir}/LICENSE.BSD3-fcitx5-qt"

echo "Bundled fcitx5 Qt5 input context plugin (${addon_name})."
