"""Counts the files that the Nautilus on this session bus has open: watch_files.py LABEL SECONDS"""
import os
import re
import subprocess
import sys
import time

label, seconds = sys.argv[1], float(sys.argv[2])


def bus(*call):
    return subprocess.run(["gdbus", "call", "--session", *call], capture_output=True, text=True, timeout=10).stdout


start = time.time()
pid = None
while pid is None and time.time() - start < 10:
    found = re.search(r"uint32 (\d+)", bus("-d", "org.freedesktop.DBus", "-o", "/org/freedesktop/DBus", "-m",
                                           "org.freedesktop.DBus.GetConnectionUnixProcessID", "org.gnome.Nautilus"))
    pid = found and found[1]
if pid is None:
    sys.exit(f"{label}: Nautilus did not start")

most_previews = most_files = 0
seen, last = set(), start
while time.time() - start < seconds:
    files = []
    for fd in os.listdir(f"/proc/{pid}/fd"):
        try:
            files.append(os.readlink(f"/proc/{pid}/fd/{fd}"))
        except OSError:     # closed in the meantime
            pass
    previews = [f for f in files if "/thumbnails/" in f]
    seen.update(previews)
    most_previews, most_files = max(most_previews, len(previews)), max(most_files, len(files))
    if previews:
        last = time.time()

with open(f"/proc/{pid}/statm") as f:
    memory = int(f.read().split()[1]) * os.sysconf("SC_PAGE_SIZE") // 2**20
print(f"{label:16} previews open at once: {most_previews:4}   all open files: {most_files:4}   "
      f"different previews seen: {len(seen):4}   last preview read after {last - start:4.1f} s   memory {memory} MB", flush=True)
