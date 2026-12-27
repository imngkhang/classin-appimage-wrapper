# Bundled runtime libraries

The AppImage is self-contained for these runtime library families, so it does not depend on host packages (or `nix-ld` overrides) for them:

* **OpenSSL 1.1**: `libssl.so.1.1`, `libcrypto.so.1.1`
* **FFmpeg 4**: `libavcodec`, `libavformat`, `libavutil`, `libavfilter`, `libavdevice`, `libavresample`, `libswresample`, `libswscale`, `libpostproc`
* **e2fsprogs**: `libcom_err`, `libext2fs`, `libe2p`, `libss`
* **libgpg-error**: `libgpg-error.so.0`
* **GMP**: `libgmp.so.10`, `libgmpxx.so.4`

OpenSSL 1.1 and most of the FFmpeg 4 libraries are already shipped inside the ClassIn package. The [bundle_compat_libs.sh](../../buildscripts/bundle_compat_libs.sh) build script downloads the remaining runtime libraries (and OpenSSL 1.1 as a fallback) from the pinned Ubuntu 20.04 packages in [compat-libs.json](../../sources/compat-libs.json) and verifies their SHA-256 checksums. Versioned and unversioned soname aliases are added, and the ELF run path of every bundled binary and library is rewritten to prefer the copy in the AppImage over host libraries.
