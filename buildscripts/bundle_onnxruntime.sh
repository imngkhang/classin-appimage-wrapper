#!/usr/bin/env bash

# This file is part of the ClassIn AppImage wrapper.
# Licensed under the GNU General Public License v3.0 only; see LICENSE.GPL3.
#
# Replace an outdated bundled ONNX Runtime with a pinned newer version that
# supports the C API requested by ClassIn's ASR decoder, and keep the original
# soname through a versioned compatibility shim.
#
# Usage: bundle_onnxruntime.sh <arch> <appdir> [onnxruntime.json]

set -euo pipefail

ARCH="${1:?Usage: $0 <arch> <appdir> [onnxruntime.json]}"
APPDIR="${2:?Usage: $0 <arch> <appdir> [onnxruntime.json]}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORT_JSON="${3:-${SCRIPT_DIR}/../onnxruntime.json}"
LIB_DIR="${APPDIR}/lib"

for cmd in jq wget tar sha256sum cc patchelf sort; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: Required command '$cmd' is not installed." >&2
    exit 1
  fi
done

if [[ ! -d "$APPDIR" ]]; then
  echo "Error: AppDir '$APPDIR' not found." >&2
  exit 1
fi

if [[ ! -f "$ORT_JSON" ]]; then
  echo "Error: ONNX Runtime manifest '$ORT_JSON' not found." >&2
  exit 1
fi

ORT_VERSION="$(jq -r '.version // empty' "$ORT_JSON")"
ORT_MIN_VERSION="$(jq -r '.minimum_bundled_version // empty' "$ORT_JSON")"
ORT_URL="$(jq -r --arg arch "$ARCH" '.architectures[$arch].url // empty' "$ORT_JSON")"
ORT_SHA256="$(jq -r --arg arch "$ARCH" '.architectures[$arch].sha256 // empty' "$ORT_JSON")"
if [[ -z "$ORT_VERSION" || -z "$ORT_MIN_VERSION" || -z "$ORT_URL" || -z "$ORT_SHA256" ]]; then
  echo "Error: No ONNX Runtime entry for architecture '$ARCH' in '$ORT_JSON'." >&2
  exit 1
fi

mkdir -p "$LIB_DIR"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

# The ASR decoder's run path contains a hard-coded path from the ClassIn build
# machine. Point it at its own directory so it finds the bundled runtime.
DECODER_LIB="${LIB_DIR}/libeeo_asr_decoder.so"
if [[ -f "$DECODER_LIB" ]]; then
  patchelf --force-rpath --set-rpath '$ORIGIN' "$DECODER_LIB"
fi

bundled_ort="$(find "$LIB_DIR" -maxdepth 1 -type f -name 'libonnxruntime.so.[0-9]*' \
  -print 2>/dev/null | sort -V | tail -n 1 || true)"
if [[ -z "$bundled_ort" ]]; then
  echo "No bundled ONNX Runtime found; nothing to replace."
  exit 0
fi

bundled_ort_name="$(basename "$bundled_ort")"
bundled_ort_version="${bundled_ort_name#libonnxruntime.so.}"
if printf '%s\n%s\n' "$ORT_MIN_VERSION" "$bundled_ort_version" | sort -V -C; then
  echo "Bundled ONNX Runtime ${bundled_ort_version} supports C API ${ORT_MIN_VERSION}, keeping it."
  exit 0
fi

echo "Replacing ONNX Runtime ${bundled_ort_version} with ${ORT_VERSION} for ASR compatibility..."
ort_archive="${TMP_DIR}/onnxruntime-${ORT_VERSION}.tgz"
downloaded=0
# Retry transient network failures so the build is less fragile.
for attempt in 1 2 3; do
  if wget -q -O "$ort_archive" "$ORT_URL"; then
    downloaded=1
    break
  fi
  echo "Warning: Download of ONNX Runtime failed (attempt ${attempt}/3)." >&2
  sleep 2
done
if [[ "$downloaded" -ne 1 ]]; then
  echo "Error: Could not download ONNX Runtime ${ORT_VERSION} from ${ORT_URL}." >&2
  exit 1
fi

actual_sha256="$(sha256sum "$ort_archive" | awk '{print $1}')"
if [[ "$actual_sha256" != "$ORT_SHA256" ]]; then
  echo "Error: SHA256 mismatch for ONNX Runtime ${ORT_VERSION}." >&2
  echo "Expected: ${ORT_SHA256}" >&2
  echo "Got:      ${actual_sha256}" >&2
  exit 1
fi

real_ort_soname="libonnxruntime.so.${ORT_VERSION}"
ort_member="$(tar -tzf "$ort_archive" | grep -E "/lib/${real_ort_soname}\$" | head -n 1 || true)"
if [[ -z "$ort_member" ]]; then
  echo "Error: ${real_ort_soname} not found in the ONNX Runtime archive." >&2
  exit 1
fi
mkdir -p "${TMP_DIR}/ort"
tar -xzf "$ort_archive" -C "${TMP_DIR}/ort" --strip-components=2 "$ort_member"
cp -a "${TMP_DIR}/ort/${real_ort_soname}" "${LIB_DIR}/${real_ort_soname}"

# Keep the soname and symbol version expected by the ASR decoder while
# forwarding calls to the newer runtime.
ort_map="${TMP_DIR}/ort_compat.map"
{
  echo "VERS_${bundled_ort_version} {"
  echo "  global:"
  echo "    OrtGetApiBase;"
  echo "    OrtSessionOptionsAppendExecutionProvider_CPU;"
  echo "  local:"
  echo "    *;"
  echo "};"
} > "$ort_map"

ort_shim="${TMP_DIR}/ort_compat_shim.so"
cc -shared -fPIC -O2 \
  -DORT_REAL_SONAME="\"${real_ort_soname}\"" \
  -Wl,-soname,"${bundled_ort_name}" \
  -Wl,--version-script,"${ort_map}" \
  -o "$ort_shim" "${SCRIPT_DIR}/ort_compat_shim.c" -ldl
# Remove compiler-injected run paths and make the shim search its own
# directory first, regardless of LD_LIBRARY_PATH or nix-ld.
patchelf --remove-rpath "$ort_shim"
patchelf --force-rpath --set-rpath '$ORIGIN' "$ort_shim"
install -m 0755 "$ort_shim" "${LIB_DIR}/${bundled_ort_name}"

for lib in "$bundled_ort_name" "$real_ort_soname"; do
  if [[ ! -e "${LIB_DIR}/${lib}" ]]; then
    echo "Error: ONNX Runtime compatibility library '${lib}' is missing from ${LIB_DIR}." >&2
    exit 1
  fi
done
