#!/bin/sh

# Copyright (C) 2026 imngkhang and collyn
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, version 3 of the License.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <https://www.fsf.org/licenses/>.

# Reusable HiDPI / UI scaling setup for ClassIn launchers.
#
# ClassIn is a Qt5 + CEF application that only ships the X11 (xcb) platform
# plugin, so under Wayland it runs through XWayland. ClassIn enables Qt's
# high-DPI support itself; a launcher only has to provide a scale factor when
# the desktop does not communicate one through Xft.dpi.
#
# This file has no AppImage-specific dependency, so a Flatpak launcher can
# reuse the same logic:
#
#   Shell launcher (AppImage, ...):
#     CLASSIN_SCALING_LIBRARY=1 . /path/to/classin-scaling.sh
#     classin_apply_scaling
#     exec /path/to/ClassIn "$@"
#
#   Any other launcher (for example a Python Flatpak wrapper):
#     sh /path/to/classin-scaling.sh env
#       -> prints the Qt scale settings as KEY=VALUE lines (may print nothing)
#     sh /path/to/classin-scaling.sh exec -- /path/to/ClassIn "$@"
#       -> applies the settings and replaces itself with ClassIn
#
# Automatic rules:
#   - Plain X11: export QT_AUTO_SCREEN_SCALE_FACTOR=1 so Qt follows Xft.dpi
#     (from XSETTINGS or X resources, as configured by GNOME/KDE/Xfce/MATE).
#   - Wayland: do nothing when the compositor scales XWayland itself (GNOME
#     and KDE default, Sway, Hyprland without force_zero_scaling). When GNOME
#     or KDE are configured to let X11 applications scale themselves, Qt still
#     follows the Xft.dpi they publish.
#   - Hyprland with xwayland:force_zero_scaling = true: read the focused
#     monitor's scale from hyprctl, or from the Hyprland IPC socket directly
#     when hyprctl is unavailable (for example inside a Flatpak sandbox where
#     $XDG_RUNTIME_DIR/hypr is exposed).
#   - QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough is exported (when unset) so
#     fractional scales from Xft.dpi or a compositor are not rounded to whole
#     numbers on GNOME/KDE/X11.
#
# CLASSIN_UI_SCALE:
#   auto (default) / off / a number such as 1.5 or 2.
# Existing QT_SCALE_FACTOR, QT_SCREEN_SCALE_FACTORS and
# QT_AUTO_SCREEN_SCALE_FACTOR settings are respected unless a numeric
# CLASSIN_UI_SCALE forces a scale.

classin_scale_is_number() {
    case "$1" in
        ''|*[!0-9.]*|.*|*.|*.*.*) return 1 ;;
        *[1-9]*) return 0 ;;
        *) return 1 ;;
    esac
}

classin_is_hyprland() {
    if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
        return 0
    fi
    case "${XDG_CURRENT_DESKTOP:-}" in
        *Hyprland*|*hyprland*) return 0 ;;
    esac
    return 1
}

classin_hyprland_instance() {
    if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
        printf '%s\n' "$HYPRLAND_INSTANCE_SIGNATURE"
        return 0
    fi
    classin_runtime="${XDG_RUNTIME_DIR:-}"
    if [ -z "$classin_runtime" ]; then
        classin_uid=$(id -u 2>/dev/null) || return 1
        classin_runtime="/run/user/$classin_uid"
    fi
    classin_hypr_dir="$classin_runtime/hypr"
    [ -d "$classin_hypr_dir" ] || return 1
    set -- "$classin_hypr_dir"/*/.socket.sock
    [ -S "$1" ] || return 1
    # With several Hyprland instances the signature is ambiguous; callers can
    # set HYPRLAND_INSTANCE_SIGNATURE explicitly.
    [ "$#" -eq 1 ] || return 1
    classin_socket="${1%/.socket.sock}"
    printf '%s\n' "${classin_socket##*/}"
}

# Prints "<force_zero_scaling> <focused_scale> <monitor_count>", where the
# scale and count are omitted if they cannot be determined.
classin_hyprland_info_hyprctl() {
    command -v hyprctl >/dev/null 2>&1 || return 1
    classin_sig=$(classin_hyprland_instance) || return 1
    classin_zero=$(HYPRLAND_INSTANCE_SIGNATURE="$classin_sig" \
        hyprctl getoption xwayland:force_zero_scaling 2>/dev/null \
        | awk '/^bool:/ { print $2; exit }')
    classin_monitors=$(HYPRLAND_INSTANCE_SIGNATURE="$classin_sig" \
        hyprctl monitors 2>/dev/null | awk '
            /^Monitor / {
                if (have) {
                    if (selected == "" && focused && scale != "") selected = scale
                    if (first == "" && scale != "") first = scale
                }
                n++; have = 1; scale = ""; focused = 0
                next
            }
            /^[[:space:]]*scale:/ { scale = $2 }
            /^[[:space:]]*focused:/ { focused = ($2 == "yes") }
            END {
                if (have) {
                    if (selected == "" && focused && scale != "") selected = scale
                    if (first == "" && scale != "") first = scale
                }
                if (selected != "") print selected, n
                else if (first != "") print first, n
            }
        ')
    [ -n "$classin_zero" ] || [ -n "$classin_monitors" ] || return 1
    if [ -n "$classin_monitors" ]; then
        printf '%s %s\n' "${classin_zero:-unknown}" "$classin_monitors"
    else
        printf '%s\n' "${classin_zero:-unknown}"
    fi
}

# Same output as classin_hyprland_info_hyprctl, but talks to the Hyprland IPC
# socket directly. This is the path used inside a Flatpak sandbox, where
# hyprctl is not installed and HYPRLAND_INSTANCE_SIGNATURE is not forwarded by
# Flatpak. Requires python3 (present in the Flatpak wrapper) and access to
# $XDG_RUNTIME_DIR/hypr (Flatpak: --filesystem=xdg-run/hypr:ro).
classin_hyprland_info_python() {
    command -v python3 >/dev/null 2>&1 || return 1
    python3 - 2>/dev/null <<'PY'
import glob
import json
import os
import socket
import sys

runtime = os.environ.get("XDG_RUNTIME_DIR") or ""
if not runtime:
    try:
        runtime = "/run/user/%d" % os.getuid()
    except Exception:
        sys.exit(1)
base = os.path.join(runtime, "hypr")

signature = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") or ""
if signature:
    candidates = [signature]
else:
    found = []
    for path in glob.glob(os.path.join(base, "*", ".socket.sock")):
        try:
            found.append((os.path.getmtime(path), os.path.basename(os.path.dirname(path))))
        except OSError:
            pass
    candidates = [name for _, name in sorted(found, reverse=True)]
if not candidates:
    sys.exit(1)


def command(socket_path, text):
    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.settimeout(2.0)
    try:
        sock.connect(socket_path)
        sock.sendall(text.encode())
        sock.shutdown(socket.SHUT_WR)
        chunks = []
        while True:
            chunk = sock.recv(65536)
            if not chunk:
                break
            chunks.append(chunk)
        return b"".join(chunks).decode("utf-8", "replace")
    finally:
        sock.close()


def bool_option(text):
    for line in text.splitlines():
        if line.startswith("bool:"):
            value = line.split(":", 1)[1].strip().lower()
            if value in ("true", "yes", "1"):
                return "true"
            if value in ("false", "no", "0"):
                return "false"
    return "unknown"


zero_scaling = "unknown"
monitors = None
for candidate in candidates:
    socket_path = os.path.join(base, candidate, ".socket.sock")
    try:
        candidate_zero = bool_option(command(socket_path, "getoption xwayland:force_zero_scaling"))
        candidate_monitors = json.loads(command(socket_path, "j/monitors"))
    except Exception:
        continue
    if isinstance(candidate_monitors, list) and candidate_monitors:
        zero_scaling = candidate_zero
        monitors = candidate_monitors
        break

if not isinstance(monitors, list) or not monitors:
    sys.exit(1)

scale = ""
for monitor in monitors:
    if monitor.get("focused") and monitor.get("scale") is not None:
        scale = monitor["scale"]
        break
if scale == "":
    for monitor in monitors:
        if monitor.get("scale") is not None:
            scale = monitor["scale"]
            break
if scale == "":
    sys.exit(1)

print("%s %s %d" % (zero_scaling, scale, len(monitors)))
PY
}

classin_hyprland_info() {
    classin_info=$(classin_hyprland_info_hyprctl 2>/dev/null) || classin_info=""
    if [ -n "$classin_info" ]; then
        printf '%s\n' "$classin_info"
        return 0
    fi
    classin_hyprland_info_python
}

classin_hyprland_monitors() {
    classin_info=$(classin_hyprland_info 2>/dev/null) || classin_info=""
    set -- $classin_info
    if [ -n "${3:-}" ]; then
        printf '%s\n' "$3"
    else
        printf '1\n'
    fi
}

classin_scale_factors() {
    classin_factor_scale="$1"
    classin_monitors="${2:-1}"
    case "$classin_monitors" in
        ''|*[!0-9]*|0) classin_monitors=1 ;;
    esac
    classin_factors=""
    classin_i=0
    while [ "$classin_i" -lt "$classin_monitors" ]; do
        classin_factors="${classin_factors:+$classin_factors;}$classin_factor_scale"
        classin_i=$((classin_i + 1))
    done
    printf '%s\n' "$classin_factors"
}

# Prints "auto-dpi" or "<scale> <monitor_count>" when the launcher should set
# a scale, and nothing when Qt/the compositor already handles scaling.
classin_auto_scale() {
    if classin_is_hyprland; then
        classin_info=$(classin_hyprland_info 2>/dev/null) || classin_info=""
        set -- $classin_info
        if [ "${1:-}" = "true" ] && [ -n "${2:-}" ]; then
            printf '%s %s\n' "$2" "${3:-1}"
        fi
        return 0
    fi

    # Plain X11: let Qt read Xft.dpi / the display DPI itself. Under Wayland,
    # other compositors either scale XWayland themselves or publish Xft.dpi
    # for X11 clients that scale themselves, so leave Qt alone there.
    if [ -z "${WAYLAND_DISPLAY:-}" ] && [ "${XDG_SESSION_TYPE:-}" != "wayland" ]; then
        printf 'auto-dpi\n'
    fi
}

# Fills CLASSIN_SCALE_AUTO, CLASSIN_SCALE_SCREEN_FACTORS and
# CLASSIN_SCALE_ROUNDING with the values the launcher should set.
classin_scale_decide() {
    CLASSIN_SCALE_AUTO=""
    CLASSIN_SCALE_SCREEN_FACTORS=""
    CLASSIN_SCALE_ROUNDING=""

    classin_mode=auto
    classin_request=""
    if [ -n "${CLASSIN_UI_SCALE:-}" ]; then
        case "$CLASSIN_UI_SCALE" in
            auto|AUTO) ;;
            off|none|disable|disabled) classin_mode=off ;;
            *)
                if classin_scale_is_number "$CLASSIN_UI_SCALE"; then
                    classin_mode=force
                    classin_request="$CLASSIN_UI_SCALE"
                fi
                ;;
        esac
    fi

    if [ "$classin_mode" = "force" ]; then
        classin_monitors=1
        if classin_is_hyprland; then
            classin_monitors=$(classin_hyprland_monitors)
        fi
        CLASSIN_SCALE_SCREEN_FACTORS=$(classin_scale_factors "$classin_request" "$classin_monitors")
    elif [ "$classin_mode" = "off" ]; then
        :
    elif [ -n "${QT_SCALE_FACTOR:-}${QT_SCREEN_SCALE_FACTORS:-}${QT_AUTO_SCREEN_SCALE_FACTOR:-}" ]; then
        # Respect an explicit Qt scaling configuration from the user's session.
        :
    else
        classin_detected=$(classin_auto_scale)
        case "$classin_detected" in
            auto-dpi)
                CLASSIN_SCALE_AUTO=1
                ;;
            ?*)
                set -- $classin_detected
                if classin_scale_is_number "${1:-}"; then
                    CLASSIN_SCALE_SCREEN_FACTORS=$(classin_scale_factors "$1" "${2:-1}")
                fi
                ;;
        esac
    fi

    # Xft.dpi commonly carries a fractional factor (for example 144 -> 1.5).
    # Qt rounds screen factors by default, which turns that into 2x (or 1x)
    # on GNOME/KDE/X11; PassThrough keeps the requested fraction. It has no
    # effect on integer scales.
    if [ -z "${QT_SCALE_FACTOR_ROUNDING_POLICY:-}" ]; then
        case "$classin_mode" in
            off)
                case "${QT_SCALE_FACTOR:-}${QT_SCREEN_SCALE_FACTORS:-}" in
                    *.*) CLASSIN_SCALE_ROUNDING=PassThrough ;;
                esac
                ;;
            *)
                CLASSIN_SCALE_ROUNDING=PassThrough
                ;;
        esac
    fi
}

classin_apply_scaling() {
    classin_scale_decide
    if [ -n "$CLASSIN_SCALE_AUTO" ]; then
        export QT_AUTO_SCREEN_SCALE_FACTOR="$CLASSIN_SCALE_AUTO"
    fi
    if [ -n "$CLASSIN_SCALE_SCREEN_FACTORS" ]; then
        export QT_SCREEN_SCALE_FACTORS="$CLASSIN_SCALE_SCREEN_FACTORS"
    fi
    if [ -n "$CLASSIN_SCALE_ROUNDING" ]; then
        export QT_SCALE_FACTOR_ROUNDING_POLICY="$CLASSIN_SCALE_ROUNDING"
    fi
}

classin_scale_env() {
    classin_scale_decide
    if [ -n "$CLASSIN_SCALE_AUTO" ]; then
        printf 'QT_AUTO_SCREEN_SCALE_FACTOR=%s\n' "$CLASSIN_SCALE_AUTO"
    fi
    if [ -n "$CLASSIN_SCALE_SCREEN_FACTORS" ]; then
        printf 'QT_SCREEN_SCALE_FACTORS=%s\n' "$CLASSIN_SCALE_SCREEN_FACTORS"
    fi
    if [ -n "$CLASSIN_SCALE_ROUNDING" ]; then
        printf 'QT_SCALE_FACTOR_ROUNDING_POLICY=%s\n' "$CLASSIN_SCALE_ROUNDING"
    fi
}

classin_scaling_main() {
    case "${1:-}" in
        env)
            classin_scale_env
            ;;
        exec)
            shift
            if [ "${1:-}" = "--" ]; then
                shift
            fi
            if [ "$#" -eq 0 ]; then
                echo "usage: $0 exec -- <command> [args...]" >&2
                return 2
            fi
            classin_apply_scaling
            exec "$@"
            ;;
        '')
            ;;
        *)
            echo "usage: $0 [env | exec -- <command> [args...]]" >&2
            return 2
            ;;
    esac
}

if [ -z "${CLASSIN_SCALING_LIBRARY:-}" ]; then
    classin_scaling_main "$@"
fi
