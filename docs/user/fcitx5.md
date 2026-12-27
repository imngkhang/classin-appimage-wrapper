# Fcitx5 input method

ClassIn's bundled Qt `xcb` platform falls back to the `compose` input context when `QT_IM_MODULE` is unset, and ClassIn clears `QT_PLUGIN_PATH` during startup, so it cannot load input method plugins installed by the host. The AppImage previously shipped only the fcitx4 input context plugin, which cannot talk to fcitx5, so typing Chinese with fcitx5 did not work.

The build now bundles the fcitx5 Qt5 platform input context plugin and its D-Bus addons library from the pinned Debian 11 `fcitx5-qt` 5.0.3 packages in [fcitx5-qt.json](../../sources/fcitx5-qt.json). `AppRun` selects `QT_IM_MODULE=fcitx5` when fcitx5 is running, and `QT_IM_MODULE=fcitx` when `XMODIFIERS`/`INPUT_METHOD` identify fcitx as the session input method but fcitx5 is not running; explicit choices such as `QT_IM_MODULE=ibus` are left untouched. The bundled fcitx4 plugin is renamed so it still wins the `fcitx` key, keeping fcitx4 setups working, while `fcitx5` selects the new plugin. ClassIn forwards Qt input method events to its embedded CEF views, so this also enables Chinese input in web content.

The bundled fcitx5-qt plugin and addons library are licensed under **BSD-3-Clause**; see [LICENSE.BSD3-fcitx5-qt](../../LICENSE.BSD3-fcitx5-qt).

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
