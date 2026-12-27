# HiDPI / UI scaling

ClassIn is a Qt5 + CEF application that only ships the X11 (`xcb`) platform plugin, so on Wayland it runs through XWayland. ClassIn enables Qt's high-DPI support itself, and its embedded CEF content follows Qt's device pixel ratio, so the launcher only has to make sure Qt receives a scale factor when the desktop does not already provide one.

The scaling logic lives in [bridge/classin-scaling.sh](../../bridge/classin-scaling.sh) and is selected automatically:

- **Plain X11** (GNOME, KDE, Xfce, MATE, Cinnamon, ...): sets `QT_AUTO_SCREEN_SCALE_FACTOR=1`, so Qt follows `Xft.dpi` from XSETTINGS/X resources (or the display DPI).
- **Wayland compositors that scale XWayland themselves** (for example GNOME/KDE with compositor-side scaling, Sway, Hyprland with `force_zero_scaling = false`): leaves Qt alone, so the compositor scales the window without double scaling.
- **GNOME and KDE configured to let X11 apps scale themselves** (KDE "Legacy X11 App Support: Apply scaling themselves", GNOME `xwayland-native-scaling`): these publish `Xft.dpi` from the session settings, which Qt reads and uses for scaling.
- **Hyprland with `xwayland { force_zero_scaling = true }`**: reads the scale of the focused monitor and exports `QT_SCREEN_SCALE_FACTORS`. The factor is repeated for every Hyprland monitor because a single value in `QT_SCREEN_SCALE_FACTORS` only applies to the first Qt screen. `hyprctl` is used when available; otherwise the helper queries the Hyprland IPC socket directly with `python3`. The instance is found from `HYPRLAND_INSTANCE_SIGNATURE`, or from the only `$XDG_RUNTIME_DIR/hypr/*/.socket.sock` when that variable is not set.
- `QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough` is exported when unset, so fractional scales from `Xft.dpi` or the compositor (for example 1.25, 1.5 on GNOME/KDE/X11) stay fractional instead of being rounded to 1x or 2x. It has no effect on integer scales.
- Existing `QT_SCALE_FACTOR`, `QT_SCREEN_SCALE_FACTORS`, `QT_AUTO_SCREEN_SCALE_FACTOR` and `QT_SCALE_FACTOR_ROUNDING_POLICY` settings are respected. If you set `QT_SCALE_FACTOR` yourself while `Xft.dpi` is also configured, keep only one of the two scaling sources, or that combination can still multiply.

`QT_SCREEN_SCALE_FACTORS` is used instead of `QT_SCALE_FACTOR` on Hyprland on purpose: X11 desktops often set `Xft.dpi` (for example 192), from which Qt derives its own screen scale factor when high-DPI scaling is enabled. `QT_SCALE_FACTOR` would multiply with that factor (2x × 2x = 4x), while `QT_SCREEN_SCALE_FACTORS` overrides the DPI-derived factor.

The automatic choice can be overridden with `CLASSIN_UI_SCALE`:

```bash
CLASSIN_UI_SCALE=1.5 ./ClassIn-*.AppImage   # force a scale factor
CLASSIN_UI_SCALE=off ./ClassIn-*.AppImage   # disable the launcher's scaling
```

`CLASSIN_UI_SCALE=auto` (the default) selects the scale automatically. A numeric value sets `QT_SCREEN_SCALE_FACTORS` (repeated for each monitor when Hyprland can report a count). With multiple monitors, ClassIn starts at the scale of the monitor that is focused when it launches.

If a desktop session does not publish `Xft.dpi` for X11 clients (for example a broken session configuration, or an autostart entry that starts before the desktop has set the scale), force the factor with `CLASSIN_UI_SCALE`.

## Reusing the scaling code in Flatpak

`bridge/classin-scaling.sh` is self-contained (POSIX sh) and has no AppImage-specific dependency, so the Flatpak wrapper can copy it into its sources, install it as `/app/bridge/classin-scaling.sh`, and either source it or invoke it:

```sh
# inside the Flatpak launcher, before exec'ing ClassIn
sh /app/bridge/classin-scaling.sh exec -- /path/to/ClassIn "$@"

# or get the settings and apply them yourself
sh /app/bridge/classin-scaling.sh env   # prints KEY=VALUE lines, possibly none
```

Inside a Flatpak sandbox the mainstream desktop paths still work because `Xft.dpi` and XSETTINGS are served by the X server the app already reaches through `--socket=x11`. No extra permission is needed for GNOME, KDE, Sway or an X11 session. For the Hyprland `force_zero_scaling` case, Flatpak does not forward `HYPRLAND_INSTANCE_SIGNATURE` and the sandbox does not contain `hyprctl`, so the helper falls back to the Hyprland IPC socket. Expose that socket directory in the Flatpak manifest:

```json
"--filesystem=xdg-run/hypr:ro"
```

and make sure `python3` is available inside the sandbox (the existing Flatpak wrapper already requires it). If the socket cannot be reached, the helper leaves scaling alone; users can still force a factor with `flatpak override --user --env=CLASSIN_UI_SCALE=1.5 cn.eeo.ClassIn`.

The helper is covered by shell tests (`sh tests/classin-scaling-test.sh`), and the Hyprland path is also exercised against a real Hyprland session. GNOME/KDE Wayland use the standard `Xft.dpi`/compositor scaling described above.
