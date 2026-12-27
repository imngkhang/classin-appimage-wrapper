#!/bin/sh

# Copyright (C) 2026 imngkhang and laishulu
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

# Tests bridge/classin-scaling.sh without a running desktop session. hyprctl
# is replaced by a stub, and the Flatpak-style IPC fallback is exercised
# against a mock Hyprland command socket.

set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
helper="$repo_dir/bridge/classin-scaling.sh"
apprun="$repo_dir/bridge/AppRun"

tmp=$(mktemp -d)
server_pid=""
cleanup() {
    if [ -n "$server_pid" ]; then
        kill "$server_pid" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup 0 1 2 15

failures=0
passed=0

assert_output() {
    name=$1
    expected=$2
    actual=$3
    passed=$((passed + 1))
    if [ "$actual" = "$expected" ]; then
        echo "ok - $name"
    else
        echo "not ok - $name"
        echo "--- expected"
        printf '%s\n' "$expected"
        echo "--- actual"
        printf '%s\n' "$actual"
        echo "---"
        failures=$((failures + 1))
    fi
}

# hyprctl stub: STUB_ZERO (bool), STUB_SCALE1/STUB_SCALE2 (monitor scales),
# STUB_FOCUS=second makes the second monitor focused.
mkdir -p "$tmp/bin"
cat > "$tmp/bin/hyprctl" <<'EOF'
#!/bin/sh
if [ "$1" = "getoption" ]; then
    printf 'bool: %s\nset: true\n' "${STUB_ZERO:-false}"
    exit 0
fi
if [ "$1" = "monitors" ]; then
    if [ "${STUB_FOCUS:-first}" = "second" ]; then
        focus1=no; focus2=yes
    else
        focus1=yes; focus2=no
    fi
    printf 'Monitor eDP-1 (ID 0):\n'
    printf '\t3840x2160@60.00000 at 0x0\n'
    printf '\tscale: %s\n' "${STUB_SCALE1:-2.00}"
    printf '\tfocused: %s\n' "$focus1"
    printf 'Monitor HDMI-A-1 (ID 1):\n'
    printf '\t1920x1080@60.00000 at 0x0\n'
    printf '\tscale: %s\n' "${STUB_SCALE2:-1.00}"
    printf '\tfocused: %s\n' "$focus2"
    exit 0
fi
exit 1
EOF
chmod +x "$tmp/bin/hyprctl"

# PATH without hyprctl (and therefore without any host Hyprland tools).
nobin="$tmp/nobin"
mkdir -p "$nobin"
for cmd in sh awk id python3; do
    path=$(command -v "$cmd" 2>/dev/null || true)
    if [ -n "$path" ]; then
        ln -s "$path" "$nobin/$cmd"
    fi
done
rm -f "$nobin/hyprctl"

run_env() {
    # run_env <PATH> [VAR=value ...]
    classin_run_path=$1
    shift
    env -i PATH="$classin_run_path" HOME="$tmp" "$@" sh "$helper" env
}

# --- mainstream desktops ------------------------------------------------
assert_output "plain X11 uses Qt DPI auto-scaling" \
    "QT_AUTO_SCREEN_SCALE_FACTOR=1
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=KDE)"

assert_output "GNOME Wayland leaves scaling to Qt/Xft.dpi" \
    "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=GNOME)"

assert_output "KDE Wayland leaves scaling to Qt/Xft.dpi" \
    "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=KDE)"

assert_output "existing fractional Qt scale keeps fractional policy" \
    "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=KDE QT_SCALE_FACTOR=1.25)"

assert_output "existing integer Qt scale is not overridden" \
    "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=KDE QT_SCALE_FACTOR=2)"

# --- Hyprland with force_zero_scaling ------------------------------------
assert_output "Hyprland force_zero_scaling uses focused monitor scale" \
    "QT_SCREEN_SCALE_FACTORS=1.5;1.5
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
        XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=test \
        STUB_ZERO=true STUB_SCALE1=1.5 STUB_SCALE2=1.00)"

assert_output "Hyprland picks the focused monitor, not the first one" \
    "QT_SCREEN_SCALE_FACTORS=1.25;1.25
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
        XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=test \
        STUB_ZERO=true STUB_FOCUS=second STUB_SCALE1=2.00 STUB_SCALE2=1.25)"

assert_output "Hyprland without force_zero_scaling is left alone" \
    "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
        XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=test \
        STUB_ZERO=false)"

assert_output "forced scale repeats for every Hyprland monitor" \
    "QT_SCREEN_SCALE_FACTORS=2;2
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
        XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=test \
        CLASSIN_UI_SCALE=2 STUB_ZERO=false)"

assert_output "CLASSIN_UI_SCALE=off disables scaling" \
    "" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=KDE CLASSIN_UI_SCALE=off)"

assert_output "CLASSIN_UI_SCALE=off still keeps a user's fractional scale" \
    "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=KDE \
        CLASSIN_UI_SCALE=off QT_SCALE_FACTOR=1.25)"

assert_output "forced scale works on non-Hyprland Wayland" \
    "QT_SCREEN_SCALE_FACTORS=1.5
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$tmp/bin:$PATH" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
        XDG_CURRENT_DESKTOP=GNOME CLASSIN_UI_SCALE=1.5)"

# --- Flatpak-style Hyprland IPC fallback ---------------------------------
if command -v python3 >/dev/null 2>&1; then
    cat > "$tmp/mock_hyprland.py" <<'PY'
import json
import os
import socket
import sys

runtime = sys.argv[1]
instance = os.path.join(runtime, "hypr", "mock-instance")
os.makedirs(instance, exist_ok=True)
path = os.path.join(instance, ".socket.sock")
try:
    os.unlink(path)
except FileNotFoundError:
    pass

server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
server.bind(path)
server.listen(16)
# A stale instance left behind by a crashed session must not break discovery.
stale = os.path.join(runtime, "hypr", "zz-stale")
os.makedirs(stale, exist_ok=True)
with open(os.path.join(stale, ".socket.sock"), "w"):
    pass
monitors = [
    {"id": 0, "name": "eDP-1", "focused": True, "scale": 1.5},
    {"id": 1, "name": "HDMI-A-1", "focused": False, "scale": 1.0},
]
while True:
    connection, _ = server.accept()
    with connection:
        data = b""
        while True:
            chunk = connection.recv(65536)
            if not chunk:
                break
            data += chunk
        request = data.decode("utf-8", "replace")
        if request.startswith("getoption"):
            connection.sendall(b"bool: true\nset: true\n")
        elif request.startswith("j/monitors"):
            connection.sendall(json.dumps(monitors).encode())
        else:
            connection.sendall(b"")
PY
    mkdir -p "$tmp/runtime"
    python3 "$tmp/mock_hyprland.py" "$tmp/runtime" >/dev/null 2>&1 &
    server_pid=$!
    tries=0
    while [ ! -S "$tmp/runtime/hypr/mock-instance/.socket.sock" ] && [ "$tries" -lt 100 ]; do
        sleep 0.05
        tries=$((tries + 1))
    done

    assert_output "Hyprland socket fallback works without hyprctl or instance env" \
        "QT_SCREEN_SCALE_FACTORS=1.5;1.5
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
        "$(run_env "$nobin" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
            XDG_CURRENT_DESKTOP=Hyprland XDG_RUNTIME_DIR="$tmp/runtime")"

    assert_output "Hyprland socket fallback honours HYPRLAND_INSTANCE_SIGNATURE" \
        "QT_SCREEN_SCALE_FACTORS=1.5;1.5
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
        "$(run_env "$nobin" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
            XDG_CURRENT_DESKTOP=Hyprland XDG_RUNTIME_DIR="$tmp/runtime" \
            HYPRLAND_INSTANCE_SIGNATURE=mock-instance)"

    assert_output "Flatpak-style app runtime uses HOST_XDG_RUNTIME_DIR socket" \
        "QT_SCREEN_SCALE_FACTORS=1.5;1.5
QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
        "$(run_env "$nobin" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
            XDG_CURRENT_DESKTOP=Hyprland XDG_RUNTIME_DIR="$tmp/app-runtime" \
            HOST_XDG_RUNTIME_DIR="$tmp/runtime" FLATPAK_ID=cn.eeo.ClassIn)"
fi

assert_output "Flatpak without Hyprland socket access stays unscaled" \
    "QT_SCALE_FACTOR_ROUNDING_POLICY=PassThrough" \
    "$(run_env "$nobin" XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
        XDG_CURRENT_DESKTOP=Hyprland XDG_RUNTIME_DIR="$tmp/no-runtime" \
        HOST_XDG_RUNTIME_DIR="$tmp/no-host-runtime" FLATPAK_ID=cn.eeo.ClassIn)"

# --- exec mode and AppRun wiring -----------------------------------------
assert_output "exec mode applies the environment and execs the target" \
    "1.5;1.5|PassThrough|argument with space" \
    "$(env -i PATH="$tmp/bin:$PATH" HOME="$tmp" XDG_SESSION_TYPE=wayland \
        WAYLAND_DISPLAY=wayland-1 XDG_CURRENT_DESKTOP=Hyprland \
        HYPRLAND_INSTANCE_SIGNATURE=test STUB_ZERO=true STUB_SCALE1=1.5 \
        sh "$helper" exec -- sh -c \
        'printf "%s|%s|%s" "$QT_SCREEN_SCALE_FACTORS" "$QT_SCALE_FACTOR_ROUNDING_POLICY" "$1"' \
        sh "argument with space")"

mkdir -p "$tmp/appdir/bridge"
cp "$apprun" "$tmp/appdir/AppRun"
cp "$helper" "$tmp/appdir/bridge/classin-scaling.sh"
cat > "$tmp/appdir/ClassIn" <<'EOF'
#!/bin/sh
printf '%s|%s|%s|%s\n' "$QT_SCREEN_SCALE_FACTORS" "$QT_AUTO_SCREEN_SCALE_FACTOR" \
    "$QT_SCALE_FACTOR_ROUNDING_POLICY" "$*"
EOF
chmod +x "$tmp/appdir/AppRun" "$tmp/appdir/ClassIn"

assert_output "AppRun sources the helper and forwards its arguments" \
    "2.00;2.00||PassThrough|--file with space" \
    "$(env -i PATH="$tmp/bin:$PATH" HOME="$tmp" APPDIR="$tmp/appdir" \
        XDG_SESSION_TYPE=wayland WAYLAND_DISPLAY=wayland-1 \
        XDG_CURRENT_DESKTOP=Hyprland HYPRLAND_INSTANCE_SIGNATURE=test \
        STUB_ZERO=true STUB_SCALE1=2.00 QT_IM_MODULE=ibus \
        "$tmp/appdir/AppRun" --file "with space")"

assert_output "AppRun follows Xft.dpi on plain X11" \
    "|1|PassThrough|" \
    "$(env -i PATH="$tmp/bin:$PATH" HOME="$tmp" APPDIR="$tmp/appdir" \
        XDG_SESSION_TYPE=x11 XDG_CURRENT_DESKTOP=KDE QT_IM_MODULE=ibus \
        "$tmp/appdir/AppRun")"

echo
echo "passed: $passed, failed: $failures"
[ "$failures" -eq 0 ]
