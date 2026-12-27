# Build from source

The `make` command detects your architecture and builds the corresponding AppImage. Type `make help` for more info. The final AppImage is placed in the `dist/` directory.

## Requirements

Before building, ensure your system meets the requirements listed in [Install and run](../user/install.md#requirements), and install the build tools for your distribution:

- **Debian / Ubuntu:**
  ```bash
  sudo apt update && sudo apt install build-essential patchelf libx11-dev libxcb1-dev libxcb-shm0-dev libxext-dev jq wget tar unzip coreutils zsync
  ```

- **Fedora / Red Hat:**
  ```bash
  sudo dnf install @development-tools patchelf libX11-devel libxcb-devel xcb-util-wm-devel libXext-devel jq wget tar unzip coreutils zsync
  ```

- **Arch Linux / Manjaro:**
  ```bash
  sudo pacman -Syu --needed base-devel patchelf libx11 libxcb jq wget tar unzip coreutils zsync libxext
  ```

- **openSUSE (Leap / Tumbleweed):**
  ```bash
  sudo zypper in -t pattern devel_basis && sudo zypper in patchelf jq wget tar unzip coreutils zsync libX11-devel libxcb-devel libXext-devel
  ```

- **Gentoo:**
  ```bash
  sudo emerge --ask sys-devel/make sys-devel/binutils dev-util/patchelf app-misc/jq net-misc/wget app-arch/tar app-arch/unzip sys-apps/coreutils net-misc/zsync x11-libs/libX11 x11-libs/libxcb x11-libs/libXext
  ```

## Build

- **Locally build an AppImage:**
  ```bash
  make
  ```

*Note: You can remove the development tools if you don't need them, but DO NOT REMOVE other packages that were installed.*

## Related development documentation

- [Bundled runtime libraries](bundle-libs.md)
- [ONNX Runtime compatibility](onnxruntime.md)
- [Shutdown crash workaround](shutdown-guard.md)
- [HiDPI scaling helper](hidpi-scaling.md)
