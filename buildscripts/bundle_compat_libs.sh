#!/usr/bin/env bash

# This file is part of the ClassIn AppImage wrapper.
# Licensed under the GNU General Public License v3.0 only; see LICENSE.GPL3.
#
# Bundle the runtime libraries that ClassIn does not ship and rewrite the
# ELF run paths so every binary and shared library prefers the copies under
# AppDir/lib instead of libraries provided by the host.
#
# Usage: bundle_compat_libs.sh <arch> <appdir> [libraries.json]

set -euo pipefail

ARCH="${1:?Usage: $0 <arch> <appdir> [libraries.json]}"
APPDIR="${2:?Usage: $0 <arch> <appdir> [libraries.json]}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LIBS_JSON="${3:-${SCRIPT_DIR}/../sources/compat-libs.json}"
LIB_DIR="${APPDIR}/lib"

for cmd in jq wget ar tar sha256sum patchelf realpath od; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: Required command '$cmd' is not installed." >&2
    exit 1
  fi
done

if [[ ! -d "$APPDIR" ]]; then
  echo "Error: AppDir '$APPDIR' not found." >&2
  exit 1
fi

if [[ ! -f "$LIBS_JSON" ]]; then
  echo "Error: Library manifest '$LIBS_JSON' not found." >&2
  exit 1
fi

mkdir -p "$LIB_DIR"

# Read the pinned packages for the requested architecture.
mapfile -t PACKAGES < <(jq -r --arg arch "$ARCH" \
  '.architectures[$arch][] | [.name, .url, .sha256] | @tsv' "$LIBS_JSON")
if [[ ${#PACKAGES[@]} -eq 0 ]]; then
  echo "Error: No packages defined for architecture '$ARCH' in '$LIBS_JSON'." >&2
  exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

index=0
for entry in "${PACKAGES[@]}"; do
  IFS=$'\t' read -r name url expected_sha256 <<< "$entry"
  index=$((index + 1))
  deb_file="${TMP_DIR}/${index}-${name}.deb"

  echo "Downloading ${name}..."
  downloaded=0
  # Retry transient network failures so the build is less fragile.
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

  # Copy only shared libraries placed directly in lib/ or usr/lib/ (or one
  # architecture-specific subdirectory). Nested modules such as the OpenSSL
  # engines are intentionally skipped.
  while IFS= read -r -d '' src; do
    dst="${LIB_DIR}/$(basename "$src")"
    # Keep libraries already shipped by ClassIn instead of downgrading them.
    if [[ ! -e "$dst" && ! -L "$dst" ]]; then
      cp -a "$src" "$dst"
    fi
  done < <(find "$pkg_dir/lib" "$pkg_dir/usr/lib" -maxdepth 2 \
              \( -type f -o -type l \) -name '*.so*' -print0 2>/dev/null || true)
done

# Link versioned sonames and unversioned linker names to each other so both
# NEEDED entries and dlopen() lookups resolve to the bundled copy.
ensure_alias() {
  local first="$1"
  local second="$2"
  if [[ -e "${LIB_DIR}/${first}" && ! -e "${LIB_DIR}/${second}" && ! -L "${LIB_DIR}/${second}" ]]; then
    ln -s "$first" "${LIB_DIR}/${second}"
  elif [[ -e "${LIB_DIR}/${second}" && ! -e "${LIB_DIR}/${first}" && ! -L "${LIB_DIR}/${first}" ]]; then
    ln -s "$second" "${LIB_DIR}/${first}"
  fi
}

# OpenSSL 1.1.
ensure_alias libssl.so.1.1 libssl.so
ensure_alias libcrypto.so.1.1 libcrypto.so

# FFmpeg 4. ClassIn ships the libraries with unversioned sonames, while
# consumers may still request the versioned names.
ensure_alias libavcodec.so libavcodec.so.58
ensure_alias libavdevice.so libavdevice.so.58
ensure_alias libavfilter.so libavfilter.so.7
ensure_alias libavformat.so libavformat.so.58
ensure_alias libavutil.so libavutil.so.56
ensure_alias libavresample.so libavresample.so.4
ensure_alias libswresample.so libswresample.so.3
ensure_alias libswscale.so libswscale.so.5
ensure_alias libpostproc.so.55 libpostproc.so

# e2fsprogs, libgpg-error, and GMP.
ensure_alias libcom_err.so.2 libcom_err.so
ensure_alias libext2fs.so.2 libext2fs.so
ensure_alias libe2p.so.2 libe2p.so
ensure_alias libss.so.2 libss.so
ensure_alias libgpg-error.so.0 libgpg-error.so
ensure_alias libgmp.so.10 libgmp.so
ensure_alias libgmpxx.so.4 libgmpxx.so

# Fail early when a future ClassIn package stops shipping one of the required
# library families instead of producing an AppImage that only works by accident.
REQUIRED_LIBS=(
  # OpenSSL 1.1.
  libssl.so.1.1
  libssl.so
  libcrypto.so.1.1
  libcrypto.so
  # FFmpeg 4.
  libavcodec.so
  libavcodec.so.58
  libavdevice.so
  libavdevice.so.58
  libavfilter.so
  libavfilter.so.7
  libavformat.so
  libavformat.so.58
  libavutil.so
  libavutil.so.56
  libavresample.so
  libavresample.so.4
  libswresample.so
  libswresample.so.3
  libswscale.so
  libswscale.so.5
  libpostproc.so.55
  libpostproc.so
  # e2fsprogs.
  libcom_err.so.2
  libcom_err.so
  libext2fs.so.2
  libext2fs.so
  libe2p.so.2
  libe2p.so
  libss.so.2
  libss.so
  # libgpg-error.
  libgpg-error.so.0
  libgpg-error.so
  # GMP.
  libgmp.so.10
  libgmp.so
  libgmpxx.so.4
  libgmpxx.so
)

missing=0
for lib in "${REQUIRED_LIBS[@]}"; do
  if [[ ! -e "${LIB_DIR}/${lib}" ]]; then
    echo "Error: Required bundled library '${lib}' is missing from ${LIB_DIR}." >&2
    missing=1
  fi
done
if [[ "$missing" -ne 0 ]]; then
  echo "Error: The ClassIn package layout may have changed; update sources/compat-libs.json or the build scripts." >&2
  exit 1
fi

# Rewrite the run path of every dynamic ELF in the AppDir. DT_RPATH is used
# instead of DT_RUNPATH so the bundled libraries are searched before
# LD_LIBRARY_PATH (nix-ld and other loaders expose host libraries there).
echo "Updating ELF run paths in ${APPDIR}..."
patched=0
while IFS= read -r -d '' file; do
  magic="$(od -An -tx1 -N4 "$file" 2>/dev/null | tr -d ' \n')"
  [[ "$magic" == "7f454c46" ]] || continue

  # Static executables have no dynamic section and need no run path.
  if ! existing="$(patchelf --print-rpath "$file" 2>/dev/null)"; then
    continue
  fi

  file_dir="$(dirname "$file")"
  rel_lib="$(realpath --relative-to="$file_dir" "$LIB_DIR")"
  if [[ "$rel_lib" == "." ]]; then
    lib_entry='$ORIGIN'
  else
    lib_entry="\$ORIGIN/${rel_lib}"
  fi

  entries=('$ORIGIN' "$lib_entry")
  if [[ -d "${LIB_DIR}/plugins" ]]; then
    rel_plugins="$(realpath --relative-to="$file_dir" "${LIB_DIR}/plugins")"
    if [[ "$rel_plugins" == "." ]]; then
      entries+=('$ORIGIN')
    else
      entries+=("\$ORIGIN/${rel_plugins}")
    fi
  fi

  if [[ -n "$existing" ]]; then
    IFS=':' read -r -a old_entries <<< "$existing"
    entries+=("${old_entries[@]}")
  fi

  new_rpath=""
  for entry in "${entries[@]}"; do
    [[ -n "$entry" ]] || continue
    case ":${new_rpath}:" in
      *":${entry}:"*) ;;
      *) new_rpath="${new_rpath:+${new_rpath}:}${entry}" ;;
    esac
  done

  patchelf --force-rpath --set-rpath "$new_rpath" "$file"
  patched=$((patched + 1))
done < <(find "$APPDIR" -type f -print0)

echo "Updated run paths for ${patched} ELF files."
