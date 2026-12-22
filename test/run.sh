#!/usr/bin/env bash
# Compares the normal Nautilus with the limited one, and tests install, check and remove.
# Everything happens on an invisible screen, with its own session bus and a temporary home folder: your own Files, settings and
# previews are not touched. Needs: gnome-shell, systemd, dbus-run-session, python3 with Pillow (python3-pil), and the build tools.
#   test/run.sh [number of pictures, default 2500]
here=$(cd "$(dirname "$0")" && pwd)

if [ "$1" != inside ]; then
    work=$(mktemp -d) || exit 1
    trap 'rm -rf -- "${work:?}"' EXIT
    echo "Making ${1:-2500} pictures ..."
    python3 "$here/make_pictures.py" "$work/pictures" "$work/home/.cache" "${1:-2500}" || exit 1
    # The invisible screen would start the IBus input helper, which reports a crash when the screen closes: put an empty one first.
    mkdir "$work/bin" && printf '#!/bin/sh\nexit 0\n' > "$work/bin/ibus-daemon" && chmod +x "$work/bin/ibus-daemon" || exit 1
    # A service of its own: every program started in here ends together with it.
    systemd-run --user --quiet --wait --pipe --collect --unit=nautilus-preview-limit-test \
        env -u DISPLAY -u WAYLAND_DISPLAY -u LD_PRELOAD -u GSK_RENDERER HOME="$work/home" XDG_CACHE_HOME="$work/home/.cache" \
        XDG_CONFIG_HOME="$work/home/.config" XDG_DATA_HOME="$work/home/.local/share" GSETTINGS_BACKEND=memory GDK_BACKEND=wayland \
        PATH="$work/bin:$work/home/.local/bin:/usr/local/bin:/usr/bin:/bin" \
        dbus-run-session -- "$here/run.sh" inside "$work" 2>"$work/log"
    result=$?
    [ $result = 0 ] || { echo "Failed. Last messages:"; tail -30 "$work/log"; }
    exit $result
fi

work=$2; failed=0
gnome-shell --headless --wayland --no-x11 --virtual-monitor 7680x4320 --wayland-display nautilus-test >/dev/null 2>&1 &
for _ in $(seq 60); do [ -S "$XDG_RUNTIME_DIR/nautilus-test" ] && break; sleep .5; done
[ -S "$XDG_RUNTIME_DIR/nautilus-test" ] || { echo "The invisible screen did not start"; exit 1; }
sleep 4
export WAYLAND_DISPLAY=nautilus-test
dbus-update-activation-environment WAYLAND_DISPLAY GDK_BACKEND GSETTINGS_BACKEND

expect() { if "${@:2}" 2>&1; then echo "PASS $1"; else echo "FAIL $1"; failed=1; fi; }
measure() {     # label, program
    "$2" --new-window "$work/pictures" >/dev/null 2>&1 &
    python3 "$here/watch_files.py" "$1" 6 | tee "$work/result"
    /usr/bin/nautilus -q >/dev/null 2>&1; sleep 2
}
previews() { grep -oP 'at once: *\K[0-9]+' "$work/result"; }

[ -e /proc/driver/nvidia/version ] && export GSK_RENDERER=ngl       # the same renderer in both runs
measure "normal" /usr/bin/nautilus
normal=$(previews)
unset GSK_RENDERER

expect "install" "$here/../install.sh"
/usr/bin/nautilus -q >/dev/null 2>&1; sleep 2
measure "with the limit" "$HOME/.local/bin/nautilus"
limited=$(previews)
expect "never more than 16 previews open (${limited:-none}, normal ${normal:-none})" test "${limited:-99}" -le 16
expect "install again" "$here/../install.sh"
/usr/bin/nautilus -q >/dev/null 2>&1; sleep 2
expect "remove" "$here/../install.sh" remove
expect "nothing left behind" test -z "$(find "$HOME/.local/bin" "$HOME/.local/lib" "$HOME/.local/share/dbus-1" -type f)"
echo "not ours" > "$HOME/.local/bin/nautilus"
"$here/../install.sh" >/dev/null 2>&1
expect "leaves a foreign start script alone" grep -qx "not ours" "$HOME/.local/bin/nautilus"
exit $failed
