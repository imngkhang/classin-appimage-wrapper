# ClassIn unofficial AppImage wrapper

## 📄 License & Disclaimer

This project is for demonstration and testing purposes ONLY, to promote this packaging format to EEO. Consider this package as "experimental" or "testing". I also invite you to request them to release an official AppImage, and if they agree, you can show this repository as a proof of concept.

This project is licensed under different terms depending on the component:

* **Wrapper & bridge scripts**: Licensed under **GPL-3.0-only** — see [LICENSE.GPL3](LICENSE.GPL3) for details.
* **Library components**: Licensed under **LGPL-3.0-only** — see [LICENSE.LGPL3](LICENSE.LGPL3) for details.

ClassIn is a registered trademark of Empower Education Online Ltd. (EEO). This project is community-maintained and is not affiliated with, supported, or endorsed by EEO. 

## Description

This is an unofficial AppImage wrapper for ClassIn, using [quick-sharun](https://github.com/pkgforge-dev/Anylinux-AppImages/blob/main/useful-tools/quick-sharun.sh) to package it

Since ClassIn only officially provides `.deb` packages (which cannot be installed directly on Red Hat, SUSE, Arch, Gentoo-based, or immutable Linux distributions), this wrapper packages and extracts the official `.deb` binaries when user builds the AppImage.

### Bundled runtime libraries

The AppImage is self-contained for these runtime library families, so it does not depend on host packages (or `nix-ld` overrides) for them:

* **OpenSSL 1.1**: `libssl.so.1.1`, `libcrypto.so.1.1`
* **FFmpeg 4**: `libavcodec`, `libavformat`, `libavutil`, `libavfilter`, `libavdevice`, `libavresample`, `libswresample`, `libswscale`, `libpostproc`
* **e2fsprogs**: `libcom_err`, `libext2fs`, `libe2p`, `libss`
* **libgpg-error**: `libgpg-error.so.0`
* **GMP**: `libgmp.so.10`, `libgmpxx.so.4`

OpenSSL 1.1 and most of the FFmpeg 4 libraries are already shipped inside the ClassIn package. The build downloads the remaining runtime libraries (and OpenSSL 1.1 as a fallback) from the pinned Ubuntu 20.04 packages in [compat-libs.json](sources/compat-libs.json) and verifies their SHA-256 checksums. Versioned and unversioned soname aliases are added, and the ELF run path of every bundled binary and library is rewritten to prefer the copy in the AppImage over host libraries.

### ONNX Runtime compatibility

ClassIn's ASR decoder (`libeeo_asr_decoder.so`) requests ONNX Runtime C API version 14, but ClassIn 6.0.11 ships `libonnxruntime.so.1.12.0`, which only supports C API versions 1 to 12. Without a fix, the application prints `The given version [14] is not supported, only version 1 to 12 is supported in this build.` at startup and the ASR module cannot initialize.

During the build, an outdated bundled ONNX Runtime is replaced with the pinned ONNX Runtime 1.14.1 runtime from the `Microsoft.ML.OnnxRuntime` NuGet package recorded in [onnxruntime.json](sources/onnxruntime.json), and a small shim is installed under the original soname (`libonnxruntime.so.1.12.0`). The manifest records both the original soname (`bundled_soname`) and the replacement runtime soname (`replacement_soname`) so other packagers such as Flatpak can locate and install both libraries. The shim keeps the original `VERS_1.12.0` symbol version and forwards `OrtGetApiBase()` to the newer runtime, while the ASR decoder's run path is pointed at the bundled library, so the decoder receives a valid C API version 14 table.

The ONNX Runtime compatibility shim (`ort/ort_compat_shim.c`, installed as `libonnxruntime.so.1.12.0`) is licensed under **LGPL-3.0-only**.

### Shutdown crash workaround

When the ClassIn window is closed, its CEF integration (`libCefControl.so`) can deliver a paint callback after `QApplication` has already cleared `QCoreApplication::self`. That callback calls `QObject::thread()` on the null pointer and crashes with `SIGSEGV`, leaving a core dump. The AppImage preloads a small `libClassInExitGuard.so` shim that makes null `QObject::thread()` calls safe and drops queued invocations with a null target object, so ClassIn exits cleanly.

The build verifies that the bundled `libQt5Core.so.5` exports both intercepted symbols (`_ZNK7QObject6threadEv` and `_ZN11QMetaObject16invokeMethodImpl...`, both with the `Qt_5` symbol version) and aborts if a future ClassIn release changes the Qt version or ABI. The guard is compiled for the target architecture; the symbol names are identical on x86_64 and aarch64.

The shutdown guard library (`guard/classin_exit_guard.c`, installed as `libClassInExitGuard.so`) is licensed under **LGPL-3.0-only**.

### HiDPI / UI scaling

ClassIn is a Qt5 + CEF application that only ships the X11 (`xcb`) platform plugin, so on Wayland it runs through XWayland. Compositors that leave XWayland windows unscaled (for example Hyprland with `xwayland { force_zero_scaling = true }`) make the application render at 1x, so the UI and its embedded web views look tiny on 4K/HiDPI displays. ClassIn already enables Qt's high-DPI support itself, and its embedded CEF content follows Qt's device pixel ratio, so the launcher only has to provide the scale factor.

`AppRun` selects it automatically:

- On Hyprland with `force_zero_scaling = true`, it reads the scale of the focused monitor from `hyprctl monitors` and exports `QT_SCREEN_SCALE_FACTORS`. The factor is repeated for every Hyprland monitor because a single value in `QT_SCREEN_SCALE_FACTORS` only applies to the first Qt screen. Fractional scales are kept as-is by also setting `QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough`.
- `QT_SCREEN_SCALE_FACTORS` is used instead of `QT_SCALE_FACTOR` on purpose: X11 desktops often set `Xft.dpi` (for example 192), from which Qt derives its own screen scale factor when high-DPI scaling is enabled. `QT_SCALE_FACTOR` would multiply with that factor (2x × 2x = 4x), while `QT_SCREEN_SCALE_FACTORS` overrides the DPI-derived factor.
- On plain X11 sessions it sets `QT_AUTO_SCREEN_SCALE_FACTOR=1`, letting Qt compute the scale from the display DPI.
- On other Wayland compositors, which already scale XWayland windows themselves, nothing is changed to avoid double scaling.
- Existing `QT_SCALE_FACTOR`, `QT_SCREEN_SCALE_FACTORS` and `QT_AUTO_SCREEN_SCALE_FACTOR` settings are respected. If you set `QT_SCALE_FACTOR` yourself while `Xft.dpi` is also configured, keep only one of the two scaling sources, or that combination can still multiply.

The automatic choice can be overridden with `CLASSIN_UI_SCALE`:

```bash
CLASSIN_UI_SCALE=1.5 ./ClassIn-*.AppImage   # force a scale factor
CLASSIN_UI_SCALE=off ./ClassIn-*.AppImage   # disable the launcher's scaling
```

`CLASSIN_UI_SCALE=auto` (the default) selects the scale automatically. A numeric value sets `QT_SCREEN_SCALE_FACTORS` (repeated for each monitor). With multiple monitors, ClassIn starts at the scale of the monitor that is focused when it launches.

### Fcitx5 input method

ClassIn's bundled Qt `xcb` platform falls back to the `compose` input context when `QT_IM_MODULE` is unset, and ClassIn clears `QT_PLUGIN_PATH` during startup, so it cannot load input method plugins installed by the host. The AppImage previously shipped only the fcitx4 input context plugin, which cannot talk to fcitx5, so typing Chinese with fcitx5 did not work.

The build now bundles the fcitx5 Qt5 platform input context plugin and its D-Bus addons library from the pinned Debian 11 `fcitx5-qt` 5.0.3 packages in [fcitx5-qt.json](sources/fcitx5-qt.json). `AppRun` selects `QT_IM_MODULE=fcitx5` when fcitx5 is running, and `QT_IM_MODULE=fcitx` when `XMODIFIERS`/`INPUT_METHOD` identify fcitx as the session input method but fcitx5 is not running; explicit choices such as `QT_IM_MODULE=ibus` are left untouched. The bundled fcitx4 plugin is renamed so it still wins the `fcitx` key, keeping fcitx4 setups working, while `fcitx5` selects the new plugin. ClassIn forwards Qt input method events to its embedded CEF views, so this also enables Chinese input in web content.

The bundled fcitx5-qt plugin and addons library are licensed under **BSD-3-Clause**; see [LICENSE.BSD3-fcitx5-qt](LICENSE.BSD3-fcitx5-qt).

If the fcitx5 candidate window is still tiny inside ClassIn on a HiDPI XWayland session, fcitx5 is drawing it itself. On an X11 display, fcitx5 only lets the client draw the candidate window when the **fcitx5 daemon** was started with `FCITX_X11_USE_CLIENT_SIDE_UI=1` (it is disabled by default). Set that variable in the environment that starts fcitx5—session environment, autostart, or systemd user service—then restart fcitx5 and ClassIn:

```bash
mkdir -p ~/.config/systemd/user/fcitx5.service.d
cat > ~/.config/systemd/user/fcitx5.service.d/client-side-ui.conf <<'EOF'
[Service]
Environment=FCITX_X11_USE_CLIENT_SIDE_UI=1
EOF
systemctl --user daemon-reload
systemctl --user restart fcitx5.service
```

The real service name may differ (`fcitx5.service`, `fcitx5-daemon.service`, or a desktop autostart entry); in that case add the variable to the session environment or autostart configuration instead.

Setting the variable only in AppRun or the ClassIn process has no effect on an already running fcitx5 daemon. With client-side UI, the bundled fcitx5-qt plugin draws the candidate window inside ClassIn and it follows ClassIn's Qt scale factor. This affects all X11/XWayland clients using the fcitx5 Qt plugin; unset it if another application's candidate window misbehaves.

## ⚠️  Known Issues
  - **✅ Fixed: Screen sharing does not work on Wayland:** Thanks to [@collyn](https://github.com/collyn) to setting up a Wayland screen-sharing bridge. The app now can share the screen on Wayland seamlessly. See [PR #3](https://github.com/imngkhang/classin-appimage-wrapper/pull/3) and [Issue #2](https://github.com/imngkhang/classin-appimage-wrapper/issues/2) for more info.
  
If you encounter any other issues, please report them on [GitHub Issues](https://github.com/imngkhang/classin-appimage-wrapper/issues).

## 📷 Screenshots:

Here is the screenshots of the app:

- ClassIn login interface: ![screenshot1.png](https://raw.githubusercontent.com/imngkhang/classin-appimage-wrapper/master/screenshots/screenshot1.png)
- ClassIn main interface:  ![screenshot2.png](https://raw.githubusercontent.com/imngkhang/classin-appimage-wrapper/master/screenshots/screenshot2.png)
- ClassIn blackboard:      ![screenshot3.png](https://raw.githubusercontent.com/imngkhang/classin-appimage-wrapper/master/screenshots/screenshot3.png)

## 🚀 Quick Start

### Requirements

Before installing or building this package, ensure your system meets the following requirements:

- **Linux**: 2.6.17 or later (because the hard dependency on openat of sharun, which doesn't have on kernels < 2.6.17)
- **Display Server**: X11 (recommended) or Wayland (with limitations)
- **glibc**: 2.28 or later, because it is *NOT an Anylinux AppImage*
- **Architecture**: `x86_64` or `aarch64`
- **Tools**: `jq`, `sha256sum`, `stat`, `wget`, `tar`, `unzip`, `ar`, `patchelf`, `make`, `zsync`, `libx11-dev`, `libxcb1-dev`, `libxcb-shm0-dev`, `libxext-dev`, from your distro
- **Gear Lever** (*optional*): Lastest version from [Flathub](https://flathub.org/en/apps/it.mijorus.gearlever)
- **AM/AppMan** (*optional*): Lastest version from [iVAN's repo](https://github.com/ivan-hc/AM)

### Install the AppImage:
I recommend using [Gear Lever](https://github.com/mijorus/gearlever) or [AM](https://github.com/ivan-hc/AM) to integrate the AppImage into your system menu.

1.  Download the latest `.AppImage` file from the [**Releases**](https://github.com/imngkhang/classin-appimage-wrapper/releases) page.
2.  Install these dependencies for Wayland screen sharing (*optional*): `xvfb`, `xdotool`, `xrandr`, `python3` with `python3-dbus` + `python3-gi`, `gstreamer1.0-plugins-base` + `gstreamer1.0-plugins-bad`, from your distro
2.  Running ClassIn by going to the [Running ClassIn](#running-classin) section.

If you are using [AM or AppMan](https://github.com/ivan-hc/AM), you can install using this command:
- For AM:
  ```bash
  am -i classin
  ```
- For AppMan:
  ```bash
  appman -i classin
  ```

### Build from source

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

- **Locally build an AppImage:**
  ```bash  
  make
  ```

The `make` command will detect your architecture and build the corresponding AppImage. Type `make help` for more info. Final AppImage will be in `dist/` directory.

*Note: You can remove the development tools if you don't need, but DO NOT REMOVE other packages that installed.*

### Running ClassIn
Using [AM/AppMan](https://github.com/ivan-hc/AM), recommended together with Gear Lever (it auto adds ClassIn to your path):
```bash
classin
```

Using [Gear Lever](https://github.com/mijorus/gearlever), recommended together with AM/AppMan:
- Using GUI:
  1. Double-click to the AppImage, a window will appear
  2. Click "Move to the app menu"
  3. Than click "Launch", you are ready to go!
- Using CLI:
  ```bash
  flatpak run it.mijorus.gearlever --integrate ClassIn-*.AppImage
  ```

Or run it manually:
```bash
chmod a+x ClassIn-*.AppImage
./ClassIn-*.AppImage
```

## 🤝 Contributing

Contributions are always welcome! You can help by:
- Reporting issues (crashes, problems, missing fonts/libs).
- Submitting PRs to update the wrapper.
- Improving the autobuild (CI) code and other parts.

Want to become a **co-maintainer**? If you use ClassIn on Linux regularly, you can join in and help maintain this package! See [this issue](https://github.com/imngkhang/classin-appimage-wrapper/issues/1) for more info.

Feel free to open an issue or submit a PR anytime!
