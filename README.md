# ClassIn unofficial AppImage wrapper

## 📄 License & Disclaimer

This project is for demonstration and testing purposes ONLY, to promote this packaging format to EEO. Consider this package as "experimental" or "testing". I also invite you to request them to release an official AppImage, and if they agree, you can show this repository as a proof of concept.

This project is licensed under different terms depending on the component:

* **Wrapper & bridge scripts**: Licensed under **GPL-3.0-only** — see [LICENSE.GPL3](LICENSE.GPL3) for details.
* **Library components**: Licensed under **LGPL-3.0-only** — see [LICENSE.LGPL3](LICENSE.LGPL3) for details.
* **Bundled fcitx5-qt components**: Licensed under **BSD-3-Clause** — see [LICENSE.BSD3-fcitx5-qt](LICENSE.BSD3-fcitx5-qt) for details.

ClassIn is a registered trademark of Empower Education Online Ltd. (EEO). This project is community-maintained and is not affiliated with, supported, or endorsed by EEO. 

## Description

This is an unofficial AppImage wrapper for ClassIn, using [quick-sharun](https://github.com/pkgforge-dev/Anylinux-AppImages/blob/main/useful-tools/quick-sharun.sh) to package it

Since ClassIn only officially provides `.deb` packages (which cannot be installed directly on Red Hat, SUSE, Arch, Gentoo-based, or immutable Linux distributions), this wrapper packages and extracts the official `.deb` binaries when user builds the AppImage.

### Technical notes

- [Bundled runtime libraries](docs/dev/bundle-libs.md): which runtime library families are bundled and how their checksums and run paths are handled.
- [ONNX Runtime compatibility](docs/dev/onnxruntime.md): how the ASR decoder's ONNX Runtime requirement is satisfied without breaking the original soname.
- [Shutdown crash workaround](docs/dev/shutdown-guard.md): the preloaded guard that prevents the CEF paint callback crash on shutdown.
- [HiDPI / UI scaling](docs/user/hidpi.md): desktop-by-desktop scaling behaviour and the `CLASSIN_UI_SCALE` override.
- [Fcitx5 input method](docs/user/fcitx5.md): how the bundled fcitx5 Qt5 input context plugin is selected, and the `FCITX_X11_USE_CLIENT_SIDE_UI=1` workaround when the candidate window is tiny on HiDPI XWayland sessions.
- [HiDPI scaling helper](docs/dev/hidpi-scaling.md): the reusable scaling helper and how to run it inside Flatpak.

See [docs/README.md](docs/README.md) for the full documentation index.

## ⚠️  Known Issues
  - **✅ Fixed: Screen sharing does not work on Wayland:** Thanks to [@collyn](https://github.com/collyn) to setting up a Wayland screen-sharing bridge. The app now can share the screen on Wayland seamlessly. See [PR #3](https://github.com/imngkhang/classin-appimage-wrapper/pull/3) and [Issue #2](https://github.com/imngkhang/classin-appimage-wrapper/issues/2) for more info.
  
If you encounter any other issues, please report them on [GitHub Issues](https://github.com/imngkhang/classin-appimage-wrapper/issues).

## 📷 Screenshots:

Here is the screenshots of the app:

- ClassIn login interface: ![screenshot1.png](https://raw.githubusercontent.com/imngkhang/classin-appimage-wrapper/master/screenshots/screenshot1.png)
- ClassIn main interface:  ![screenshot2.png](https://raw.githubusercontent.com/imngkhang/classin-appimage-wrapper/master/screenshots/screenshot2.png)
- ClassIn blackboard:      ![screenshot3.png](https://raw.githubusercontent.com/imngkhang/classin-appimage-wrapper/master/screenshots/screenshot3.png)

## 🚀 Quick Start

See [Install and run](docs/user/install.md) for requirements, installing the AppImage, and running ClassIn. To build the AppImage yourself, see [Build from source](docs/dev/build.md).

## 🤝 Contributing

Contributions are always welcome! You can help by:
- Reporting issues (crashes, problems, missing fonts/libs).
- Submitting PRs to update the wrapper.
- Improving the autobuild (CI) code and other parts.

Want to become a **co-maintainer**? If you use ClassIn on Linux regularly, you can join in and help maintain this package! See [this issue](https://github.com/imngkhang/classin-appimage-wrapper/issues/1) for more info.

Feel free to open an issue or submit a PR anytime!
