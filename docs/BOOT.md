# Boot: GRUB, splash and init

## GRUB

`bootloader/grub/grub.cfg` defines the menu; `bootloader/grub/theme.txt`
draws the Tux splash full-screen and docks the boot menu in the lower
third (selection = ice-blue bar, `select.png`). The theme is referenced
with `set theme=themes/tuxroot/theme.txt` (relative to the GRUB prefix on
the ISO).

Entries and their kernel command lines:

| Entry                     | cmdline                                  |
|---------------------------|------------------------------------------|
| text system (default)     | `console=tty0 console=ttyS0,115200 mode=text quiet` |
| guided demo tour          | `... mode=tour quiet`                    |
| installer                 | `... mode=install quiet`                 |
| desktop                   | `... mode=desktop quiet`                 |
| verbose boot              | `... mode=verbose`                       |
| reboot                    | (GRUB's own `reboot` command)            |

Dual console is deliberate: VGA shows the splash and the login, the serial
port captures everything for headless machines and CI logs.

## Kernel command line knobs (read by `/init`)

* `mode=text|tour|install|desktop|verbose` — what to run after boot.
* `tuxroot.root=/dev/sdaX` — production installs: mount this as root
  (squashfs tried first, then ext4/xfs) and `switch_root` into it.
* `tuxroot.autostart=desktop` — reserved for kiosk setups.
* `tuxroot.verbose` — same as `mode=verbose`.

## init flow

The full ISO boots in **two stages**, because the whole rootfs (~800 MB,
~7k files) cannot ride along as a cpio initramfs — the kernel's ramfs
unpack died with "write error" at ~1.3 GB peak RAM. Instead:

**Stage 1 — the 2.1 MB overlay initramfs** (`initramfs/overlay-init` +
`overlay-init.d/overlayroot`, PID 1):

1. mount proc/sys/dev, then insmod `isofs`, `loop`, `squashfs`, `overlay`
   — the boot-critical modules ship *inside* the stub (chicken-and-egg:
   the full module tree normally lives on the ISO itself);
2. mount the ISO (`/dev/sr0`), loop-mount `/tuxroot/rootfs.sqfs`;
3. layer a tmpfs upper over the squashfs lower (overlayfs; falls back to
   read-only if the kernel lacks it) → a writable live session;
4. `exec switch_root` into the real `/init` on the new root (`exec` is
   REQUIRED — busybox switch_root insists on being PID 1).

**Stage 2 — the rootfs `/init`** (`initramfs/init`):

1. mount `/proc /sys /dev /run`, set hostname, quiet the kernel log level.
2. if `/dev/fb0` exists: fork `tuxsplash /splash/frames 150`.
3. route:
   * `tuxroot.root=` given and is a block device → mount + `switch_root`
     (production installs);
   * `/etc/tuxroot-live` present (live ISO) → `mode=desktop` hands tty1
     to `tuxroot-live-desktop` (X kiosk), `mode=install` to
     `tuxroot-live-session` (X + zenity wizard), `mode=tour` runs the
     guided tour once, otherwise busybox init with autologin shells;
   * otherwise (demo image) → stop the splash, then run the tour script,
     the text-install demo, a desktop notice, or busybox init, depending
     on `mode=`.
4. `stop_splash()` touches `/run/tuxroot-splash-stop`; tuxsplash exits and
   the screen is cleared for the console.

## Splash frames

`branding/framebuffer/frames/frame-{00..100}.bmp` (step 10, 11 frames) —
1024x768 24-bit BMPs rendered from the logo by `branding/make-splash.sh`
(also regenerates the GRUB `splash.png`). tuxsplash nearest-neighbour-scales
them to whatever framebuffer resolution vesafb picked (640x480 … 1280x800+).
They loop until the system is ready, so boot always looks alive, however
long it takes.
