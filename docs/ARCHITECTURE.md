# TuxRoot architecture

## Boot chain

```
 power on
    |
    v
 GRUB 2 (BIOS+UEFI El Torito ISO)
    |   theme: branding/grub/theme  ->  Tux splash, menu docked below
    |   entries: text / tour / installer / desktop / verbose
    v
 Linux 6.12 LTS  (arch/x86/boot/bzImage, LOCALVERSION=-tuxroot)
    |   console=tty0 console=ttyS0,115200  mode=<x>  [tuxroot.root=DEV]
    v
 overlay initramfs (2.1 MB stub, PID 1)            [full ISO]
    |   insmod isofs/loop/squashfs/overlay -> mount ISO ->
    |   loop-mount /tuxroot/rootfs.sqfs -> overlayfs (tmpfs upper) ->
    |   exec switch_root into the real /init below
    v
 rootfs /init  (busybox ash)
    |   1. mount proc/sys/dev/run
    |   2. fork tuxsplash: animates /splash/frames/*.bmp on /dev/fb0
    |   3a. tuxroot.root=DEV  -> mount squashfs/ext4, switch_root /sbin/init
    |   3b. /etc/tuxroot-live -> live image: shells, or auto X sessions
    |       (desktop kiosk / installer wizard / guided tour per mode=)
    |   3c. otherwise         -> demo image: tour/install-demo/text shell
    v
 busybox init  ->  /etc/inittab
    |   demo:  autologin root shells (live-ISO style)
    |   full:  getty on tty1-6 + ttyS0
    v
 user logs in  ->  tuxroot help | desktop | installer
```

## The splash animator (`initramfs/tuxsplash/tuxsplash.c`)

~300 lines of C, no dependencies beyond libc:

* parses uncompressed 24/32-bit BMP frames (pre-rendered with ImageMagick
  from the TuxRoot logo: logo + title + filling ice-blue progress bar),
* opens `/dev/fb0`, reads `fb_var_screeninfo`, packs RGB into whatever
  pixel format the firmware/KMS provides (16/24/32 bpp),
* centers and cycles frames every 150 ms until `/run/tuxroot-splash-stop`
  appears or SIGTERM arrives,
* exits silently with no framebuffer (serial-only boots are unaffected).

## Size budget (demo ISO)

| Component            | Size        |
|----------------------|-------------|
| kernel (bzImage)     | ~12 MB      |
| initramfs (gzip)     | ~6 MB       |
| GRUB + theme         | ~2 MB       |
| **ISO total**        | **~35 MB**  |

Idle RAM of the text system: ~15-20 MB. Desktop (X + JWM + xcalc + xterm):
~25 MB. Firefox: its own business (~400 MB+).

## Size budget (full ISO)

| Component                | Size        |
|--------------------------|-------------|
| kernel (bzImage)         | ~13.7 MB    |
| initramfs (overlay stub) | ~2.1 MB     |
| rootfs.sqfs (squashfs)   | ~313 MB     |
| GRUB + theme             | ~2 MB       |
| **ISO total**            | **~351 MB** |

The squashfs holds the Alpine-musl base + X stack + Firefox ESR; the
live session's writes land on a tmpfs upper (overlayfs), so the base
stays read-only and power-cut friendly. Boot needs ~768 MB RAM for the
text system, ~1 GB for the desktop.

## Design decisions

* **BusyBox, not systemd.** PID 1 is a 2 MB static binary with an inittab.
  Fewer moving parts, faster boot, easier to audit.
* **musl/Alpine for the full image.** The demo image is pure static
  BusyBox; the full image uses Alpine's musl packages for the X stack —
  small, security-updated, and boring in the best way.
* **JWM over Openbox/mutter.** One binary, one config file, no D-Bus, no
  daemon farm. The whole "desktop" is X + one WM + two autostarted apps.
* **zenity over GTK/Qt apps.** The installer wizard reuses GTK (already
  pulled in by zenity) but ships zero custom GUI code; the text installer
  is a pure-sh fallback for serial/headless installs.
* **Immutable-ish base.** The live ISO runs a read-only squashfs with a
  tmpfs upper (overlayfs); production installs get their own ext4 root.
  Power-cut friendly.
* **Every GUI feature has a CLI twin.** `tuxroot` is the control panel;
  `desktop`/`installer` are aliases; the tour is scriptable.
