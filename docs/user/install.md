# Install and run

## Requirements

Before installing or building this package, ensure your system meets the following requirements:

- **Linux**: 2.6.17 or later (because the hard dependency on openat of sharun, which doesn't have on kernels < 2.6.17)
- **Display Server**: X11 (recommended) or Wayland (with limitations)
- **glibc**: 2.28 or later, because it is *NOT an Anylinux AppImage*
- **Architecture**: `x86_64` or `aarch64`
- **Tools**: `jq`, `sha256sum`, `stat`, `wget`, `tar`, `unzip`, `ar`, `patchelf`, `make`, `zsync`, `libx11-dev`, `libxcb1-dev`, `libxcb-shm0-dev`, `libxext-dev`, from your distro
- **Gear Lever** (*optional*): Lastest version from [Flathub](https://flathub.org/en/apps/it.mijorus.gearlever)
- **AM/AppMan** (*optional*): Lastest version from [iVAN's repo](https://github.com/ivan-hc/AM)

## Install the AppImage

I recommend using [Gear Lever](https://github.com/mijorus/gearlever) or [AM](https://github.com/ivan-hc/AM) to integrate the AppImage into your system menu.

1.  Download the latest `.AppImage` file from the [**Releases**](https://github.com/imngkhang/classin-appimage-wrapper/releases) page.
2.  Install these dependencies for Wayland screen sharing (*optional*): `xvfb`, `xdotool`, `xrandr`, `python3` with `python3-dbus` + `python3-gi`, `gstreamer1.0-plugins-base` + `gstreamer1.0-plugins-bad`, from your distro
3.  Run ClassIn by following the [Running ClassIn](#running-classin) section.

If you are using [AM or AppMan](https://github.com/ivan-hc/AM), you can install using this command:
- For AM:
  ```bash
  am -i classin
  ```
- For AppMan:
  ```bash
  appman -i classin
  ```

## Running ClassIn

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

## See also

- [HiDPI / UI scaling](hidpi.md)
- [Fcitx5 input method](fcitx5.md)
- [Build from source](../dev/build.md)
