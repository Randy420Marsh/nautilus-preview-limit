#!/usr/bin/env bash
# Sets up (or repairs) nautilus-preview-limit for the current user. Safe to run again at any time; needs no sudo.
#   ./install.sh           build, set up, then check
#   ./install.sh check     only check
#   ./install.sh remove    undo everything
here=$(cd "$(dirname "$0")" && pwd)
lib="${HOME:?}/.local/lib/nautilus-limit"; start="$HOME/.local/bin/nautilus"; services="$HOME/.local/share/dbus-1/services"
names="org.gnome.Nautilus org.freedesktop.FileManager1"

die() { echo "$*" >&2; exit 1; }
bus() { gdbus call --session -d org.freedesktop.DBus -o /org/freedesktop/DBus -m "org.freedesktop.DBus.$1" "${@:2}"; }
ours() { grep -q nautilus-limit "$1" 2>/dev/null; }                      # is this start script from here?
our_service() { grep -qxF "Exec=$start --gapplication-service" "$1" 2>/dev/null; }

check() {
    local pid ok=1
    bus StartServiceByName org.gnome.Nautilus 0 >/dev/null || die "Nautilus did not start"     # without a window; does nothing if it runs
    pid=$(bus GetConnectionUnixProcessID org.gnome.Nautilus | sed 's/.* //' | tr -dc 0-9)
    [ -n "$pid" ] && [ -r "/proc/$pid/maps" ] || die "Nautilus did not start"
    if grep -q nautilus-limit/limit.so "/proc/$pid/maps"; then echo "OK   preview limit is loaded"; else echo "NO   preview limit is not loaded"; ok=0; fi
    if [ "$(awk '/open files/{print $4}' "/proc/$pid/limits")" -ge 65536 ]; then echo "OK   may open 65536 files"; else echo "NO   still the small file limit"; ok=0; fi
    if [ -e /proc/driver/nvidia/version ]; then
        if tr '\0' '\n' < "/proc/$pid/environ" | grep -qE '^GSK_RENDERER=(ngl|gl)$'; then echo "OK   uses OpenGL (NVIDIA)"; else echo "NO   does not use OpenGL (NVIDIA)"; ok=0; fi
    fi
    if command -v nm >/dev/null && ! nm -D /usr/bin/nautilus | grep -q g_file_read_async; then
        echo "NOTE this Nautilus version loads files in another way: the preview limit has no effect"
    fi
    echo "     open right now: $(find "/proc/$pid/fd" -mindepth 1 2>/dev/null | wc -l) files, $(/usr/bin/nautilus --version 2>/dev/null)"
    if [ $ok = 0 ]; then
        echo "If Files was already open: close its windows, run 'nautilus -q', then './install.sh check'. If that does not help, log out and in."
        return 1
    fi
}

[ "$(id -u)" != 0 ] || die "Run this as your normal user, not as root."
case "${1:-install}" in
check) check ;;
remove)
    if ours "$start"; then rm "${start:?}"; fi
    for n in $names; do if our_service "$services/$n.service"; then rm "${services:?}/${n:?}.service"; fi; done
    rm -f "${lib:?}/limit.so" "${lib:?}/limit.so.new"
    rmdir "$lib" 2>/dev/null
    bus ReloadConfig >/dev/null
    echo "Removed. Close the windows of Files and run 'nautilus -q' (or log out and in) to use the normal one again." ;;
install)
    [ -x /usr/bin/nautilus ] || die "/usr/bin/nautilus not found: this is for GNOME Files installed as a normal package."
    command -v gcc >/dev/null && command -v pkg-config >/dev/null && pkg-config --exists gio-2.0 ||
        die "Missing build tools. Ubuntu/Debian: sudo apt install gcc pkg-config libglib2.0-dev"
    # Never replace something that belongs to another tool.
    if [ -e "$start" ] && ! ours "$start"; then die "$start already exists and is not from this project: nothing was changed."; fi
    for n in $names; do
        if [ -e "$services/$n.service" ] && ! our_service "$services/$n.service"; then
            die "$services/$n.service already exists and is not from this project: nothing was changed."
        fi
    done
    mkdir -p "$lib" "$(dirname "$start")" "$services" || exit 1
    # shellcheck disable=SC2046
    gcc -O2 -Wall -shared -fPIC "$here/limit.c" -o "$lib/limit.so.new" $(pkg-config --cflags --libs gio-2.0) -ldl &&
        mv "$lib/limit.so.new" "$lib/limit.so" || die "Building limit.so failed."
    install -m 755 "$here/nautilus-start.sh" "$start" || exit 1
    for n in $names; do printf '[D-BUS Service]\nName=%s\nExec=%s --gapplication-service\n' "$n" "$start" > "$services/$n.service"; done
    bus ReloadConfig >/dev/null
    echo "Installed."
    check ;;
*) sed -n 2,5p "$0"; exit 2 ;;
esac
