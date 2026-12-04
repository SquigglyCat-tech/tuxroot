# TuxRoot Linux 1.0 "Emperor"

**Tiny. Text-first. Reliable.**

TuxRoot is a small x86_64 Linux distribution built around a simple idea:
the system should live in a terminal, and everything graphical should be
optional, tiny, and fast. It boots to a text login in seconds, runs on
absurdly small hardware, and — when you ask for it — offers a graphical
desktop that idles at ~25 MB of RAM (plus Firefox, because the web is
what it is), and a friendly graphical installer.

The mascot is the Tuxroot logo: **Tux with a `tuxroot` belly and an exclamation
mark**, used across the GRUB splash, the animated boot splash, the desktop
wallpaper, menus and icons.

![TuxRoot desktop](demo/screenshots/desktop-jwm.png)

---

## What's in the box

| Layer          | Choice                                      | Why                                   |
|----------------|---------------------------------------------|---------------------------------------|
| Kernel         | Linux 6.12 LTS, custom `-tuxroot` config    | stable, tiny, built-in drivers        |
| Init / PID 1   | BusyBox 1.38 init (static)                  | no systemd, ~2 MB, boots instantly    |
| Userspace base | BusyBox applets (demo) / Alpine musl (full) | small, audited, reliable              |
| Bootloader     | GRUB 2 + custom splash theme                | the Tuxroot logo, menu over the splash|
| Boot splash    | `tuxsplash` — 300-line C fbdev animator     | animated logo + progress bar          |
| Desktop        | Xorg + **JWM** (single-binary WM)           | ~25 MB idle, no compositor, no DE     |
| Browser        | Firefox ESR (auto-starts with desktop)      | "normal apps" requirement             |
| Calculator     | xcalc (auto-starts with desktop)            | tiny, classic, keyboard-friendly      |
| Installer      | zenity wizard + text fallback               | graphical in the boot menu, CLI twin  |
| Root fs        | squashfs+overlay live / ext4 installed  | immutable base, recoverable           |

## Boot menu

![GRUB splash](demo/screenshots/grub-menu.png)

The initramfs then plays an animated framebuffer splash built from the
logo (progress bar fills while the system comes up):

![Boot splash](demo/screenshots/boot-splash.png)

…and hands over to the text-first console:

![Text console](demo/screenshots/console.png)

1. **TuxRoot Linux 1.0  (text system)** — default. Autologin root shell.
2. **TuxRoot Desktop  (X + JWM + Firefox + Calculator)** — the full graphical session.
3. **TuxRoot Installer  (graphical zenity wizard)** — live session: JWM + wizard.
4. **TuxRoot guided demo tour  (automatic)** — scripted showcase (great for CI).
5. **TuxRoot Linux  (verbose boot)** — full kernel log, nothing quieted.
6. **Reboot**

## Quick start (demo ISO, boots in QEMU)

```sh
# build the boot chain (needs gcc/make + grub/xorriso/mtools/cpio)
make demo                      # ~38 MB ISO

# run it
qemu-system-x86_64 -cdrom demo/tuxroot-1.0-demo-amd64.iso -m 512 -vga std

# the full desktop ISO (351 MB; give the VM >= 1 GB for the desktop)
make full
qemu-system-x86_64 -cdrom demo/tuxroot-1.0-amd64.iso -m 1024 -vga std
```

Or headless with screenshots (see `demo/qemu-run.sh`, `demo/qemu-ctl.sh`):

```sh
demo/qemu-run.sh &             # serial log + HMP monitor on :4444
demo/qemu-ctl.sh shot grub.png # screendump the VGA -> PNG
```

## The graphical side

The desktop starts **xcalc and Firefox automatically** (that was the
spec), on your Tux wallpaper. These are real framebuffer captures from
the full ISO running under QEMU — text console first, then the desktop:

![Text console](demo/screenshots/full-console.png)
![TuxRoot desktop](demo/screenshots/full-desktop.png)
![Firefox ESR autostart](demo/screenshots/full-desktop-firefox.png)

The JWM root menu (right-click the desktop, or the "Tux" tray button):

![Desktop root menu](demo/screenshots/desktop-rootmenu.png)

The installer is a zenity wizard — welcome → disk → layout → account →
confirm → progress → done — launched by the "Installer" boot entry:

![Installer welcome](demo/screenshots/full-installer-welcome.png)
![Installer done](demo/screenshots/installer-7-done.png)

## Repository layout

```
tuxroot/
├── branding/          logo-derived assets: GRUB splash, fb frames, wallpaper, icons
├── bootloader/grub/   grub.cfg + custom theme (menu docked over the logo)
├── initramfs/         /init, tuxsplash (C), rootfs overlay (inittab, issue, motd…)
├── system/            tuxroot CLI, guided tour, wrappers, APKBUILDs
├── desktop/           tuxroot-desktop, session, live kiosk session, jwmrc
├── installer/         zenity wizard, text installer, live X session
├── build/
│   ├── demo/          build-iso.sh  (tested here, ~35 MB text ISO)
│   └── build-full.sh  full desktop ISO (Alpine-based, needs network)
├── demo/              built ISOs, screenshots, QEMU helpers
└── docs/              architecture, boot, desktop, installer, build guides
```

## Building the full (desktop) ISO

```sh
make full        # ~10-20 min, needs network + the same toolchain
```

See [docs/BUILD.md](docs/BUILD.md) for prerequisites and every knob.

## Honesty corner

* The **demo ISO** (text system, splash, boot menu, text installer demo)
  is built and boot-tested with QEMU in this repo's development session.
* The **full ISO** (351 MB) is built and boot-tested too: it boots the
  overlay live system (ISO → squashfs → writable tmpfs upper), plays the
  animated splash, and reaches the text console, the desktop (Xorg + JWM
  + your wallpaper + xcalc + Firefox ESR) and the graphical zenity
  installer. The console/desktop screenshots above are its actual QEMU
  framebuffer captures.
* The desktop and installer configs were additionally validated under
  Xvfb on the host; the root-menu and wizard-step screenshots come from
  there. Rebuilding the full ISO needs network (Alpine packages) and the
  kernel steps in [docs/BUILD.md](docs/BUILD.md).
* Firefox is the one honest memory hog (~400-800 MB). Everything else on
  the desktop combined idles around 25 MB. That's the deal you make with
  the web.

## License

MIT — see [LICENSE](LICENSE). Penguin approved.
