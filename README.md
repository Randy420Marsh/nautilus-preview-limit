# nautilus-preview-limit

A small workaround for GNOME Files (Nautilus) 50 freezing or crashing with **"Too many open files"** in folders with many pictures or videos.

Previews keep working. Nautilus just opens at most 16 cached previews at a time instead of hundreds. The Nautilus program itself is not changed, everything is installed in your home folder, and no `sudo` is needed.

| Folder with 2,500 pictures, 641 of them loaded at once | Normal Nautilus 50.2.2 | With this workaround |
|---|---:|---:|
| Preview files open at the same time | **641** | **16** |
| All files open at the same time | 718 | 93 |
| Previews loaded | 641 | 641 |
| Last preview read after | 1.0 s | 0.7 s |
| Memory | 441 MB | 376 MB |

One run of [`test/run.sh`](test/run.sh) on the computer described under [Tested with](#tested-with). Times and memory vary a little between runs.

## Do you have this problem?

Typical signs:

- Files stops responding or closes by itself, often after it has been open for hours, or in a folder with hundreds of pictures.
- The log has a line like this:

  ```
  Creating pipes for GWakeup: Too many open files
  ```

Search the log of the last week:

```bash
journalctl --user --since "7 days ago" | grep -i "too many open files"
```

See how many files Nautilus has open right now, and its limit (the first number):

```bash
ls /proc/$(pgrep -x nautilus | head -1)/fd | wc -l
grep "open files" /proc/$(pgrep -x nautilus | head -1)/limits
```

If the count gets close to the limit (usually 1024) while you open big picture folders, this workaround is for you. Files can also freeze for other reasons, such as a slow network drive, and this will not help with those.

## Install

You need the build tools. On Ubuntu or Debian:

```bash
sudo apt install gcc pkg-config libglib2.0-dev
```

Then, in the folder of this repository:

```bash
./install.sh
nautilus -q          # closes all windows of Files; the next one starts with the workaround
./install.sh check
```

The check should say:

```
OK   preview limit is loaded
OK   may open 65536 files
OK   uses OpenGL (NVIDIA)
```

The last line only appears with the NVIDIA driver. If the check says `NO`, log out and in, then check again.

**After a system update:** run `./install.sh check`. Updates do not overwrite the files in your home folder, so normally there is nothing to do. If something is missing, run `./install.sh` again.

**Remove:** `./install.sh remove`, then `nautilus -q`.

## Tested with

| | Version |
|---|---|
| System | Ubuntu 26.04.1 LTS, x86_64 |
| Kernel | 7.0.0-48-generic |
| **GNOME Files (Nautilus)** | **50.2.2** (`1:50.2.2-0ubuntu0.2`) |
| GNOME Shell | 50.1 (`50.1-0ubuntu1.5`), Wayland |
| GTK | 4.22.4 (`4.22.4+ds-0ubuntu0.2`) |
| GLib | 2.88.0 (`2.88.0-1ubuntu0.1`) |
| libadwaita | 1.9.1 (`1.9.1-0ubuntu0.2`) |
| Glycin | 2.1.5 (`2.1.5+ds-0ubuntu0.2`) |
| glibc | 2.43 (`2.43-2ubuntu2.8`) |
| GCC | 15.2.0 |
| Graphics | NVIDIA GeForce RTX 5090, driver 620.73.04 (open kernel module) |
| Processor | Intel Core Ultra 7 270K Plus |

This is the only computer it has been tested on. AMD and Intel graphics, X11 and other distributions are untested.

### Which Nautilus versions?

| Nautilus | Opens previews without a limit? | Workaround |
|---|---|---|
| 49 and older | The code in question is not there | Not tested, probably not useful |
| 50.0, 50.5 | Yes, same code | Should work, not tested |
| **50.2.2** | **Yes, measured** | **Tested** |
| 51.0, 51.2, and `main` on 2026-12-23 | Yes, same code | Should work, not tested |

Apart from 50.2.2, this comes from reading the source code of those versions, not from running them.

Also required: Nautilus installed as a normal package in `/usr/bin/nautilus` (not Flatpak or Snap) and GLib 2.56 or newer. The NVIDIA part needs a GTK version that knows the `ngl` renderer.

## What goes wrong

**1. Every preview is opened at once.** For each picture that comes into view or close to it, `src/nautilus-image.c` opens the cached preview with `g_file_read_async()`. There is no limit on how many. The files are then decoded by only about ten threads, so in a big folder hundreds of open files wait for their turn.

**2. The limit is low.** Programs in a desktop session may usually open 1024 files. When Nautilus reaches that, GLib cannot create a pipe it needs, and stops the program.

**3. On NVIDIA, part of the limit is already used up.** GTK draws with Vulkan by default, and the Vulkan driver keeps many connections to `/dev/nvidia0` open. A new Nautilus window had 40 of them with Vulkan and 12 with OpenGL. In long sessions the number was much higher: 381 after an hour and a half.

In the crash that led to this project, Nautilus had 560 connections to `/dev/nvidia0` and 365 previews open. We saw the number of NVIDIA connections grow in daily use, but could not reproduce that growth in short tests, so its exact cause is unknown.

## What the workaround does

| Safeguard | Where |
|---|---|
| At most 16 cached previews are open at once. The newest request goes first, so what you are looking at loads before what you scrolled past. | [`limit.c`](limit.c), a small library loaded into Nautilus with `LD_PRELOAD` |
| Nautilus may open 65536 files instead of 1024. | [`nautilus-start.sh`](nautilus-start.sh) |
| With the NVIDIA driver, GTK draws with OpenGL instead of Vulkan. | [`nautilus-start.sh`](nautilus-start.sh) |

The library only holds back files whose path contains `/thumbnails/`. All other files are opened as before. It has no network code and writes nothing to disk.

Installed files:

```
~/.local/lib/nautilus-limit/limit.so
~/.local/bin/nautilus                                               starts /usr/bin/nautilus with the safeguards
~/.local/share/dbus-1/services/org.gnome.Nautilus.service           makes the desktop use that start script
~/.local/share/dbus-1/services/org.freedesktop.FileManager1.service the same for "Show in folder" in other programs
```

If one of these files already exists and is not from this project, the installer stops without changing anything.

### Settings

Set these as environment variables for your session, for example in `~/.config/environment.d/nautilus.conf`, then log in again:

| Variable | Default | Meaning |
|---|---|---|
| `NAUTILUS_PREVIEW_LIMIT` | `16` | How many cached previews may be open at once |
| `GSK_RENDERER` | `ngl` with NVIDIA, otherwise GTK's own choice | How GTK draws. This variable affects all GTK 4 programs. |

## Good to know

- Programs that Nautilus starts directly can inherit the higher file limit and, with NVIDIA, the OpenGL setting. They do not get the preview library.
- The limit covers *reading* previews that already exist. *Creating* new ones is a separate part of Nautilus with its own limit.
- This is a workaround. The real solution is a limit in Nautilus itself. Once that exists, you can remove this.

## Test it yourself

```bash
sudo apt install python3-pil
test/run.sh
```

This takes about half a minute. It makes 2,500 pictures, opens them in the normal and in the limited Nautilus on an invisible screen, and counts the open files. It also tests install, check and remove. It uses a temporary home folder, so your own files, settings and previews are not touched. It needs GNOME Shell and systemd.

## License

[MIT](LICENSE). Not affiliated with the GNOME project.
