#!/usr/bin/env bash

# This file is part of the ClassIn AppImage wrapper.
# Licensed under the GNU General Public License v3.0 only; see LICENSE.GPL3.
#
# Keep the ONNX Runtime symbol-version map and bundled soname manifest in sync
# with the libonnxruntime soname bundled in the ClassIn packages. When the new
# packages all bundle the same version, the VERS_* node in ort/ort_compat.map
# and bundled_soname in sources/onnxruntime.json are updated in place.
#
# Usage: update_ort_map.sh <classin.deb> [<classin.deb> ...]

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORT_MAP="${ORT_MAP:-${SCRIPT_DIR}/../ort/ort_compat.map}"
ORT_JSON="${ORT_JSON:-${SCRIPT_DIR}/../sources/onnxruntime.json}"

if [[ $# -eq 0 ]]; then
  echo "Usage: $0 <classin.deb> [<classin.deb> ...]" >&2
  exit 1
fi

for cmd in ar tar sort sed grep cmp mktemp jq; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: Required command '$cmd' is not installed." >&2
    exit 1
  fi
done

if [[ ! -f "$ORT_MAP" ]]; then
  echo "Error: ONNX Runtime version map '$ORT_MAP' not found." >&2
  exit 1
fi

if [[ ! -f "$ORT_JSON" ]]; then
  echo "Error: ONNX Runtime manifest '$ORT_JSON' not found." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# Print the highest libonnxruntime.so version bundled at the same path the
# build uses (opt/apps/classin/lib becomes AppDir/lib).
detect_bundled_version() {
  local deb="$1"
  local member listing version
  if [[ ! -f "$deb" ]]; then
    echo "Error: Package '$deb' not found." >&2
    return 1
  fi

  member="$(ar t "$deb" | grep -E '^data\.tar(\.(xz|gz|bz2|zst))?$' | head -n 1 || true)"
  if [[ -z "$member" ]]; then
    echo "Error: No data archive found in '$deb'." >&2
    return 1
  fi

  case "$member" in
    *.xz) listing="$(ar p "$deb" "$member" | tar -tJf -)" ;;
    *.zst) listing="$(ar p "$deb" "$member" | tar --zstd -tf -)" ;;
    *.gz) listing="$(ar p "$deb" "$member" | tar -tzf -)" ;;
    *.bz2) listing="$(ar p "$deb" "$member" | tar -tjf -)" ;;
    *) listing="$(ar p "$deb" "$member" | tar -tf -)" ;;
  esac

  version="$(printf '%s\n' "$listing" \
    | sed -n 's#^\(\./\)*opt/apps/classin/lib/libonnxruntime\.so\.\([0-9][0-9A-Za-z._-]*\)$#\2#p' \
    | sort -V | tail -n 1)"
  printf '%s' "$version"
}

version=""
for deb in "$@"; do
  deb_version="$(detect_bundled_version "$deb")"
  if [[ -z "$deb_version" ]]; then
    echo "Warning: No bundled libonnxruntime.so version found in '$deb'; skipping." >&2
    continue
  fi
  echo "Detected bundled ONNX Runtime ${deb_version} in ${deb}."
  if [[ -z "$version" ]]; then
    version="$deb_version"
  elif [[ "$version" != "$deb_version" ]]; then
    echo "Error: Bundled ONNX Runtime versions differ across packages: ${version} vs ${deb_version}." >&2
    exit 1
  fi
done

if [[ -z "$version" ]]; then
  echo "No bundled ONNX Runtime found in the provided packages; keeping $ORT_MAP and $ORT_JSON unchanged."
  exit 0
fi

new_map="${TMP_DIR}/ort_compat.map"
sed "s/^VERS_[^[:space:]]* {/VERS_${version} {/" "$ORT_MAP" > "$new_map"
if ! grep -Fq "VERS_${version} {" "$new_map"; then
  echo "Error: Failed to update the version in $ORT_MAP (no VERS_* block found)." >&2
  exit 1
fi

if cmp -s "$new_map" "$ORT_MAP"; then
  echo "ONNX Runtime version map already uses VERS_${version}."
else
  cat "$new_map" > "$ORT_MAP"
  echo "Updated ONNX Runtime version map to VERS_${version}."
fi

soname="libonnxruntime.so.${version}"
new_json="${TMP_DIR}/onnxruntime.json"
if ! jq --arg soname "$soname" '.bundled_soname = $soname' "$ORT_JSON" > "$new_json"; then
  echo "Error: Failed to update bundled_soname in $ORT_JSON." >&2
  exit 1
fi
if cmp -s "$new_json" "$ORT_JSON"; then
  echo "ONNX Runtime manifest already records bundled_soname ${soname}."
else
  cat "$new_json" > "$ORT_JSON"
  echo "Updated ONNX Runtime manifest bundled_soname to ${soname}."
fi
