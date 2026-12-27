# HiDPI scaling helper

The scaling rules are described in [HiDPI / UI scaling](../user/hidpi.md). They are implemented in [bridge/classin-scaling.sh](../../bridge/classin-scaling.sh), a self-contained POSIX shell script with no AppImage-specific dependency.

## Using it from the AppImage

`AppRun` sources the helper and calls `classin_apply_scaling` before executing ClassIn.

## Reusing it in a Flatpak wrapper

The Flatpak wrapper can copy the helper into its sources, install it as `/app/bridge/classin-scaling.sh`, and either source it or invoke it:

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

Inside the sandbox, `XDG_RUNTIME_DIR` points at the app's private runtime directory, while a granted host runtime subdirectory such as `xdg-run/hypr` is mounted under `/run/user/$UID/hypr`. The helper therefore searches `HOST_XDG_RUNTIME_DIR` when set, `XDG_RUNTIME_DIR`, and `/run/user/$UID` when running inside Flatpak, so the Hyprland socket is found without `hyprctl` or `HYPRLAND_INSTANCE_SIGNATURE`.

Make sure `python3` is available inside the sandbox (the existing Flatpak wrapper already requires it). If the socket cannot be reached, the helper leaves scaling alone; users can still force a factor with `flatpak override --user --env=CLASSIN_UI_SCALE=1.5 cn.eeo.ClassIn`.

## Testing

The helper is covered by shell tests (`sh tests/classin-scaling-test.sh`), and the Hyprland path is also exercised against a real Hyprland session.

To run the test suite (or any command that uses the helper) inside a Flatpak sandbox instead of on the host, use [tests/run-in-flatpak.sh](../../tests/run-in-flatpak.sh). It creates a temporary Flatpak build sandbox with the repository exposed read-only:

```sh
# Run the HiDPI scaling test suite inside Flatpak
tests/run-in-flatpak.sh

# Run the helper itself inside Flatpak and print the Qt settings it selects
tests/run-in-flatpak.sh sh "$PWD/bridge/classin-scaling.sh" env
```

The runner needs `flatpak` and an installed `org.freedesktop.Sdk` runtime (default `25.08`; override it with `CLASSIN_FLATPAK_RUNTIME` / `CLASSIN_FLATPAK_RUNTIME_VERSION`).
