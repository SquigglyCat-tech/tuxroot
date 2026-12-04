# Building TuxRoot

## Prerequisites (Debian/Ubuntu-style host)

```sh
sudo apt install gcc make bison flex bc libelf-dev \
                 grub-pc-bin grub-efi-amd64-bin grub-efi-amd64-signed \
                 xorriso mtools cpio gzip xz-utils \
                 imagemagick            # branding regeneration (optional)
```

## 1. The kernel (6.12 LTS, custom config)

```sh
cd build/demo
curl -O https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-6.12.120.tar.xz
tar xJf linux-6.12.120.tar.xz && cd linux-6.12.120
make defconfig
./scripts/config \
  --enable  EXT4_FS SQUASHFS ISO9660_FS BLK_DEV_SD BLK_DEV_SR SATA_AHCI \
            ATA_PIIX VIRTIO_BLK VIRTIO_PCI VIRTIO_NET E1000 \
            FB FRAMEBUFFER_CONSOLE FB_VESA VGA_CONSOLE \
            SERIAL_8250 SERIAL_8250_CONSOLE DEVTMPFS DEVTMPFS_MOUNT \
  --set-str DEFAULT_HOSTNAME tuxroot --set-str LOCALVERSION -tuxroot
make olddefconfig && make -j$(nproc) bzImage
```

(That is exactly the config `build-iso.sh` expects; the drivers matter for
real hardware: SATA/AHCI, virtio, e1000, plus fbcon for the splash.)

For the **full ISO** the same tree additionally builds these as modules —
the overlay initramfs insmods them before the squashfs can mount, and
`build-full.sh` packs the installed tree into the rootfs (the four
boot-critical ones into the stub):

```sh
./scripts/config --enable OVERLAY_FS --enable SQUASHFS --enable BLK_DEV_LOOP \
                 --enable ISO9660_FS        # built as =m for the live boot
```

## 2. BusyBox (static)

```sh
cd build/demo
curl -O https://busybox.net/downloads/busybox-1.38.0.tar.bz2
tar xjf busybox-1.38.0.tar.bz2 && cd busybox-1.38.0
yes "" | make defconfig
sed -i 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
yes "" | make olddefconfig
make -j$(nproc)            # NOTE: CONFIG_TC must stay off (see FAQ below)
```

## 3. Demo ISO (text-first, ~35 MB) — the path tested in this repo

```sh
make demo                  # = build/demo/build-iso.sh
```

Produces `demo/tuxroot-1.0-demo-amd64.iso` (BIOS + UEFI El Torito).
Boot it:

```sh
qemu-system-x86_64 -cdrom demo/tuxroot-1.0-demo-amd64.iso -m 512 -vga std
# headless + screenshots:
demo/qemu-run.sh &  demo/qemu-ctl.sh shot out.png
```

## 4. Full ISO (desktop + Firefox + graphical installer)

```sh
make full                  # = build/build-full.sh   (needs network, ~15 min)
```

Assembles an Alpine-musl live rootfs (`apk-static` + minirootfs), adds
Xorg/JWM/xcalc/Firefox ESR/zenity plus all TuxRoot files, and wraps it
with the same kernel/GRUB/splash chain. Output:
`demo/tuxroot-1.0-amd64.iso`.

Status: **built and boot-verified in QEMU.** The full ISO boots the
overlay live system (ISO → squashfs → tmpfs-upper overlay), plays the
animated splash, and reaches the text console, the desktop (Xorg + JWM +
wallpaper + xcalc + Firefox ESR) and the graphical zenity installer —
see `demo/screenshots/full-*.png` (real framebuffer captures). Give the
VM ≥ 1 GB RAM (`MEM=1024`); the text system is fine at 768 MB.

Gotchas found the hard way (all handled by the scripts now):

* Alpine's `jwm` reads its system config from **/etc/system.jwmrc** — the
  jwm package ships a generic sample there. `build-full.sh` overwrites
  that path with the TuxRoot theme; installing only
  /etc/jwm/system.jwmrc leaves the sample (black root, default tray) in
  charge.
* `/init` must `exec switch_root` — busybox switch_root insists on being
  PID 1.
* Firefox needs `/dev/shm` — `/etc/init.d/sysinit` mounts it.
* ash reports an unterminated quote at a *later* line than the fault —
  when a shipped script misbehaves, parse-check with
  `busybox ash -n` before believing the line number.

## 5. Packaging for existing Alpine systems

`system/packages/*/APKBUILD` turn the TuxRoot pieces into real packages:

```sh
for p in tuxroot-artwork tuxroot-splash tuxroot-desktop tuxroot-installer; do
  (cd system/packages/$p && abuild-check? )   # wire sources per APKBUILD 'source='
done
```

(They are provided as clean starting points; point `source=` at your own
tarball of the relevant directory and fill `sha512sums`.)

## Regenerating branding

```sh
cd branding
# GRUB splash (1024x768) + animated framebuffer frames (1024x768, step 10):
sh make-splash.sh

# wallpaper (floating penguin, transparent logo):
magick logo-source.png -alpha set -fuzz 6% -fill none -draw "color 5,5 floodfill" logo-cut.png
magick -size 1024x768 gradient:'#ffffff'-'#cfe4f7' \( logo-cut.png -resize x500 \) \
       -gravity center -composite -type TrueColor -depth 8 \
       -define png:color-type=2 wallpaper/tuxroot-wallpaper.png
```

Note: the uploaded logo PNG is fully opaque (alpha=1 everywhere) — the
flood-fill from an interior point is what creates real transparency
without punching holes in the penguin's white belly.

## FAQ

**Q: BusyBox build dies in `networking/tc.c` with `TCA_CBQ_MAX undeclared`?**
A: New kernel UAPI headers dropped CBQ. Keep `CONFIG_TC` off (it's traffic
shaping; a tiny distro doesn't shape traffic).

**Q: GRUB theme doesn't render in my VM?**
A: GRUB needs the theme *inside* the ISO under the prefix
(`/boot/grub/themes/tuxroot/`) and `set theme=themes/tuxroot/theme.txt`
relative to the prefix. `build-iso.sh` does both; PNGs must be 8-bit
RGB/RGBA (16-bit grayscale PNGs don't decode in GRUB).

**Q: JWM rejects my config?**
A: 2.4.x syntax differs from old tutorials: no `<Taskbar>`, wallpaper via
`<Desktops><Background>`, key actions are `exec:...` text, tray is a
top-level `<Tray>`. See docs/DESKTOP.md.
