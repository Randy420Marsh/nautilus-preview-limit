#!/bin/sh
# nautilus-preview-limit: starts the normal GNOME Files (Nautilus) with safeguards against "Too many open files".
#  - at most 16 cached previews are open at the same time (limit.c; other number: NAUTILUS_PREVIEW_LIMIT)
#  - Nautilus may open 65536 files instead of the usual 1024
#  - NVIDIA only: OpenGL instead of Vulkan, because Vulkan keeps more connections to the graphics card open (other choice: GSK_RENDERER)
ulimit -Sn 65536 2>/dev/null || ulimit -Sn "$(ulimit -Hn)" 2>/dev/null
if [ -e /proc/driver/nvidia/version ]; then
    export GSK_RENDERER="${GSK_RENDERER:-ngl}"
fi
limiter="$HOME/.local/lib/nautilus-limit/limit.so"
if [ -r "$limiter" ]; then
    export NAUTILUS_LD_PRELOAD="$LD_PRELOAD"        # programs opened from Nautilus get this back
    export LD_PRELOAD="$limiter${LD_PRELOAD:+:$LD_PRELOAD}"
fi
exec /usr/bin/nautilus "$@"
