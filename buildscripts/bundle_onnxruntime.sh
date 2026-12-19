#!/usr/bin/env bash

# This file is part of the ClassIn AppImage wrapper.
# Licensed under the GNU General Public License v3.0 only; see LICENSE.GPL3.
#
# Replace an outdated bundled ONNX Runtime with a pinned newer version from the
# Microsoft.ML.OnnxRuntime NuGet package that supports the C API requested by
# ClassIn's ASR decoder, and keep the original soname through a versioned
# compatibility shim.
#
# Usage: bundle_onnxruntime.sh <arch> <appdir> [sources/onnxruntime.json]

set -euo pipefail

ARCH="${1:?Usage: $0 <arch> <appdir> [sources/onnxruntime.json]}"
APPDIR="${2:?Usage: $0 <arch> <appdir> [sources/onnxruntime.json]}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ORT_JSON="${3:-${SCRIPT_DIR}/../sources/onnxruntime.json}"
LIB_DIR="${APPDIR}/lib"

for cmd in jq wget unzip sha256sum cc patchelf sort; do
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
ORT_BUNDLED_SONAME="$(jq -r '.bundled_soname // empty' "$ORT_JSON")"
ORT_REPLACEMENT_SONAME="$(jq -r '.replacement_soname // empty' "$ORT_JSON")"
ORT_URL="$(jq -r '.url // empty' "$ORT_JSON")"
ORT_SHA256="$(jq -r '.sha256 // empty' "$ORT_JSON")"
ORT_MEMBER="$(jq -r --arg arch "$ARCH" '.architectures[$arch].member // empty' "$ORT_JSON")"
if [[ -z "$ORT_VERSION" || -z "$ORT_MIN_VERSION" || -z "$ORT_BUNDLED_SONAME" ||
      -z "$ORT_REPLACEMENT_SONAME" || -z "$ORT_URL" || -z "$ORT_SHA256" ||
      -z "$ORT_MEMBER" ]]; then
  echo "Error: No ONNX Runtime entry for architecture '$ARCH' in '$ORT_JSON'." >&2
  exit 1
fi

if [[ "$ORT_REPLACEMENT_SONAME" != "libonnxruntime.so.${ORT_VERSION}" ]]; then
  echo "Error: replacement_soname '${ORT_REPLACEMENT_SONAME}' does not match version '${ORT_VERSION}' in '${ORT_JSON}'." >&2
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
if [[ "$bundled_ort_name" != "$ORT_BUNDLED_SONAME" ]]; then
  echo "Error: Found bundled ONNX Runtime '${bundled_ort_name}', but '${ORT_JSON}' records '${ORT_BUNDLED_SONAME}'." >&2
  echo "Error: Update bundled_soname in the ONNX Runtime manifest." >&2
  exit 1
fi
bundled_ort_version="${bundled_ort_name#libonnxruntime.so.}"
if printf '%s\n%s\n' "$ORT_MIN_VERSION" "$bundled_ort_version" | sort -V -C; then
  echo "Bundled ONNX Runtime ${bundled_ort_version} supports C API ${ORT_MIN_VERSION}, keeping it."
  exit 0
fi

echo "Replacing ONNX Runtime ${bundled_ort_version} with ${ORT_VERSION} for ASR compatibility..."
ort_package="${TMP_DIR}/microsoft.ml.onnxruntime.${ORT_VERSION}.nupkg"
downloaded=0
# Retry transient network failures so the build is less fragile.
for attempt in 1 2 3; do
  if wget -q -O "$ort_package" "$ORT_URL"; then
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

actual_sha256="$(sha256sum "$ort_package" | awk '{print $1}')"
if [[ "$actual_sha256" != "$ORT_SHA256" ]]; then
  echo "Error: SHA256 mismatch for ONNX Runtime ${ORT_VERSION}." >&2
  echo "Expected: ${ORT_SHA256}" >&2
  echo "Got:      ${actual_sha256}" >&2
  exit 1
fi

real_ort_soname="${ORT_REPLACEMENT_SONAME}"
mkdir -p "${TMP_DIR}/ort"
if ! unzip -p "$ort_package" "$ORT_MEMBER" > "${TMP_DIR}/ort/${real_ort_soname}" ||
   [[ ! -s "${TMP_DIR}/ort/${real_ort_soname}" ]]; then
  echo "Error: ${ORT_MEMBER} not found in the ONNX Runtime package." >&2
  exit 1
fi
cp -a "${TMP_DIR}/ort/${real_ort_soname}" "${LIB_DIR}/${real_ort_soname}"

# Keep the soname and symbol version expected by the ASR decoder while
# forwarding calls to the newer runtime. The linker version script lives in
# ort/ort_compat.map so changes to the exported symbols are visible in source
# instead of being generated at build time.
ort_map="${SCRIPT_DIR}/../ort/ort_compat.map"
if [[ ! -f "$ort_map" ]]; then
  echo "Error: ONNX Runtime compatibility version script '$ort_map' not found." >&2
  exit 1
fi
if ! grep -Fq "VERS_${bundled_ort_version} {" "$ort_map"; then
  echo "Error: $ort_map does not define VERS_${bundled_ort_version}, which is required by ${bundled_ort_name}." >&2
  echo "Error: Update ort/ort_compat.map for the bundled ONNX Runtime version." >&2
  exit 1
fi

ort_shim="${TMP_DIR}/ort_compat_shim.so"
cc -shared -fPIC -O2 \
  -DORT_REAL_SONAME="\"${real_ort_soname}\"" \
  -Wl,-soname,"${bundled_ort_name}" \
  -Wl,--version-script,"${ort_map}" \
  -o "$ort_shim" "${SCRIPT_DIR}/../ort/ort_compat_shim.c" -ldl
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
