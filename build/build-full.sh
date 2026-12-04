#!/bin/sh
# ==========================================================================
#  build-full.sh -- TuxRoot Linux 1.0 "Emperor" FULL ISO builder
# --------------------------------------------------------------------------
#  Produces demo/tuxroot-1.0-amd64.iso:
#
#    * Alpine 3.25 minirootfs + Xorg/JWM/xcalc/Firefox ESR/zenity (via apk)
#    * every TuxRoot file: /init, tuxsplash + frames, desktop session,
#      graphical + text installers, the tuxroot CLI, JWM config, wallpaper
#    * the whole rootfs packed as a SQUASHFS image (/tuxroot/rootfs.sqfs)
#      that the small initramfs loop-mounts, layers a tmpfs upper over
#      (overlayfs when the kernel has it, read-only otherwise), and pivots
#      into.  /init sees /etc/tuxroot-live and boots the text system /
#      desktop / graphical installer per mode=...
#      (the earlier "whole rootfs in the initramfs" design died with
#       "Initramfs unpacking failed: write error" at ~1.28 GB peak RAM --
#       the overlay design needs only a few hundred MB at boot)
#    * boot skeleton (kernel, GRUB, theme, El Torito BIOS+UEFI images)
#      reused from the verified demo ISO -- build that one first
#
#  Needs:  network + curl, tar, cpio (GNU), gzip, xorriso, python3, make/gcc,
#          mksquashfs (squashfs-tools)
#  Run:    sh build/build-full.sh          (~10-20 min cold, ~5 min warm)
# ==========================================================================
set -eu

REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=$REPO/build/demo/work-full
DEMO_ISO=$REPO/demo/tuxroot-1.0-demo-amd64.iso
OUT=$REPO/demo/tuxroot-1.0-amd64.iso

ALPINE_REL=3.25.0
REPO_VER=v3.25
CDN=https://dl-cdn.alpinelinux.org/alpine
MAIN_URL=$CDN/$REPO_VER/main/x86_64
COM_URL=$CDN/$REPO_VER/community/x86_64
MINI_URL=$CDN/latest-stable/releases/x86_64/alpine-minirootfs-$ALPINE_REL-x86_64.tar.gz
APK_STATIC_VER=3.0.11-r0

# The full ISO boots the custom kernel built by 'make kernel' (see
# docs/BUILD.md) -- it carries overlayfs/squashfs/loop as modules and the
# modules tree is shipped inside the rootfs so the initramfs can insmod
# them before mounting the squashfs.
KVER=6.12.120
KBUILD=$REPO/build/demo/linux-$KVER
BZIMAGE=$KBUILD/arch/x86/boot/bzImage
MODINST=$WORK/modinst

R=$WORK/root          # rootfs being assembled
ISO=$WORK/isoroot     # ISO 9660 tree

log() { printf '\n=== %s ===\n' "$*"; }
die() { printf '\nFATAL: %s\n' "$*" >&2; exit 1; }

# --- 0. preflight ------------------------------------------------------------
for c in curl tar cpio gzip xorriso python3 make install sed mksquashfs; do
    command -v "$c" >/dev/null 2>&1 || die "missing host tool: $c"
done
[ -f "$DEMO_ISO" ] || die "demo ISO not found: $DEMO_ISO
build-full.sh reuses its verified boot skeleton (kernel, GRUB, theme,
El Torito images).  Run 'make demo' first."
[ -f "$BZIMAGE" ] || die "custom kernel not built: $BZIMAGE
run the kernel steps in docs/BUILD.md (defconfig + CONFIG_OVERLAY_FS=m,
CONFIG_SQUASHFS=m, CONFIG_BLK_DEV_LOOP=m, then 'make -j2 bzImage')."

# --- 1. boot skeleton from the demo ISO --------------------------------------
log "extracting boot skeleton from demo ISO"
# xorriso restores ISO permissions (read-only files/dirs) -- make them
# removable before wiping a previous extraction
if [ -d "$WORK/skel" ]; then chmod -R u+wX "$WORK/skel" 2>/dev/null || true; fi
rm -rf "$WORK/skel"
mkdir -p "$WORK"
xorriso -indev "$DEMO_ISO" -osirrox on -extract / "$WORK/skel" >/dev/null 2>&1
[ -f "$WORK/skel/boot/vmlinuz" ] || die "could not extract the demo ISO"

# swap in the custom kernel (the demo skeleton carries the older one)
chmod u+w "$WORK/skel/boot/vmlinuz" 2>/dev/null || true
cp "$BZIMAGE" "$WORK/skel/boot/vmlinuz"

# --- 2. Alpine minirootfs ------------------------------------------------------
log "fetching alpine-minirootfs-$ALPINE_REL"
# a previous ISO tree may contain read-only dirs (xorriso restores ISO
# permissions) -- make everything removable first
for d in "$R" "$ISO"; do
    if [ -d "$d" ]; then chmod -R u+wX "$d" 2>/dev/null || true; fi
done
rm -rf "$R" "$ISO"
mkdir -p "$R"
curl -fsSL --retry 3 -o "$WORK/minirootfs.tar.gz" "$MINI_URL"
tar -xzf "$WORK/minirootfs.tar.gz" -C "$R"
# keep the apk download cache across rebuilds (lives outside the rootfs)
if [ -d "$WORK/apkcache" ]; then
    mkdir -p "$R/var/cache"
    mv "$WORK/apkcache" "$R/var/cache/apk"
fi

# --- 3. apk-static (the sandbox has no root, so we ship apk itself) -----------
log "fetching apk-tools-static"
APKPKG="$WORK/apk-tools-static-$APK_STATIC_VER.apk"
if ! curl -fsSL --retry 3 -o "$APKPKG" "$MAIN_URL/apk-tools-static-$APK_STATIC_VER.apk"; then
    V=$(curl -fsSL "$MAIN_URL/" | grep -oE 'apk-tools-static-[0-9][^"-]*-r[0-9]+\.apk' | sort -uV | tail -1)
    [ -n "$V" ] || die "cannot locate apk-tools-static under $MAIN_URL"
    APKPKG="$WORK/$V"
    curl -fsSL --retry 3 -o "$APKPKG" "$MAIN_URL/$V"
fi
APKREL=$(tar -tzf "$APKPKG" 2>/dev/null | grep -E '(^|/)sbin/apk\.static$' | head -1)
[ -n "$APKREL" ] || die "sbin/apk.static not found inside $APKPKG"
# (tar prints harmless APK-TOOLS.checksum.SHA1 extended-header warnings)
tar -xzf "$APKPKG" -C "$R" "$APKREL" 2>/dev/null || true
tar -xzf "$APKPKG" -C "$R" "./${APKREL#./}" 2>/dev/null || true
[ -f "$R/sbin/apk.static" ] || mv "$R/${APKREL#./}" "$R/sbin/apk.static" 2>/dev/null || true
[ -f "$R/sbin/apk.static" ] || die "extracting apk.static failed"
chmod 755 "$R/sbin/apk.static"
rm -f "$APKPKG"

# --- 4. repositories + package set ---------------------------------------------
log "writing /etc/apk/repositories"
# NB: apk appends "<arch>/APKINDEX.tar.gz" to each repository line, so these
# are the branch roots (no /x86_64 suffix -- that would 404 the index)
cat > "$R/etc/apk/repositories" <<EOF
$CDN/$REPO_VER/main
$CDN/$REPO_VER/community
EOF

# every name below was verified against the v3.25 indexes; grub/grub-efi give
# the installer its grub-install/grub-mkconfig, font-misc-misc + font-cursor-misc
# are the X core fonts JWM/xcalc/xterm draw with (TTF alone is not enough),
# util-linux provides lsblk/blkid for the installer's disk step.
PKGS_CORE="
xorg-server xf86-input-libinput xf86-video-fbdev xinit xsetroot
mesa-gl jwm xcalc xterm firefox-esr zenity
font-dejavu font-terminus font-misc-misc font-cursor-misc font-alias
doas util-linux rsync sgdisk e2fsprogs dosfstools openssl ca-certificates
grub grub-efi
"
log "apk update (fetching package indexes)"
# NB: --usermode is only needed for db-creating ops (add); update rejects it
"$R/sbin/apk.static" --root "$R" update \
    > "$WORK/apk-update.log" 2>&1 \
    || { tail -15 "$WORK/apk-update.log"; die "apk update failed"; }

log "apk add: X + JWM + Firefox + installer + tooling (the long part)"
"$R/sbin/apk.static" --root "$R" --usermode --initdb add $PKGS_CORE \
    > "$WORK/apk.log" 2>&1 \
    || { tail -25 "$WORK/apk.log"; die "apk add failed -- see $WORK/apk.log"; }
grep -aE '^(Installing|OK: [0-9]+ packages)' "$WORK/apk.log" | tail -2 || true
du -sh "$R" | awk '{print "rootfs size after apk: " $1}'

# --- 5. TuxRoot overlay + files -------------------------------------------------
log "laying down TuxRoot files"
O=$REPO/initramfs/rootfs-overlay/etc
for f in issue motd profile hosts hostname fstab inittab; do
    if [ -f "$O/$f" ]; then cp "$O/$f" "$R/etc/$f"; fi
done
mkdir -p "$R/etc/init.d"
cp "$O/init.d/sysinit" "$R/etc/init.d/sysinit"
chmod 755 "$R/etc/init.d/sysinit"
# the overlay's passwd/group are demo-rootfs artifacts; on the Alpine rootfs
# keep the real ones and just clear root's password (live image, autologin)
sed -i 's|^root:[^:]*:|root::|' "$R/etc/passwd"
if [ -f "$R/etc/shadow" ]; then sed -i 's|^root:[^:]*:|root::|' "$R/etc/shadow"; fi
: > "$R/etc/tuxroot-live"          # marker: /init takes the live-ISO path
chmod 644 "$R/etc/tuxroot-live"

# PID 1 + framebuffer splash animator (static ELF -> runs on musl too)
install -m755 "$REPO/initramfs/init" "$R/init"
make -s -C "$REPO/initramfs/tuxsplash" all >/dev/null 2>&1 \
    || die "tuxsplash build failed"
install -m755 "$REPO/initramfs/tuxsplash/tuxsplash" "$R/tuxsplash"
mkdir -p "$R/splash/frames"
cp "$REPO"/branding/framebuffer/frames/frame-*.bmp "$R/splash/frames/"

# desktop + installers + CLI + wrappers
mkdir -p "$R/usr/bin" "$R/usr/local/bin" "$R/usr/share/tuxroot/icons" "$R/etc/jwm"
install -m755 "$REPO/system/tuxroot"                 "$R/usr/bin/tuxroot"
install -m755 "$REPO/system/tuxroot-tour"            "$R/usr/bin/tuxroot-tour"
install -m755 "$REPO/desktop/tuxroot-session"        "$R/usr/bin/tuxroot-session"
install -m755 "$REPO/desktop/tuxroot-live-desktop"   "$R/usr/bin/tuxroot-live-desktop"
install -m755 "$REPO/desktop/tuxroot-desktop"        "$R/usr/bin/tuxroot-desktop"
install -m755 "$REPO/installer/live-session.sh"      "$R/usr/bin/tuxroot-live-session"
install -m755 "$REPO/installer/live-xsession"        "$R/usr/share/tuxroot/live-xsession"
install -m755 "$REPO/installer/tuxroot-installer"    "$R/usr/bin/tuxroot-installer"
install -m755 "$REPO/installer/tuxroot-install-text" "$R/usr/bin/tuxroot-install-text"
install -m755 "$REPO/system/wrappers/desktop"        "$R/usr/local/bin/desktop"
install -m755 "$REPO/system/wrappers/installer"      "$R/usr/local/bin/installer"
install -m644 "$REPO/desktop/jwm/jwmrc"              "$R/etc/jwmrc"
install -m644 "$REPO/desktop/jwm/jwmrc"              "$R/etc/jwm/system.jwmrc"
# NB: the Alpine jwm package is built to read its SYSTEM config from
# /etc/system.jwmrc (it ships a generic sample there).  Overwrite it with
# the TuxRoot theme so a plain `jwm` picks up the wallpaper + Tux menu.
install -m644 "$REPO/desktop/jwm/jwmrc"              "$R/etc/system.jwmrc"
install -m644 "$REPO/branding/wallpaper/tuxroot-wallpaper.png" \
                                                      "$R/usr/share/tuxroot/wallpaper.png"
install -m644 "$REPO/branding/png/icon-48.png"        "$R/usr/share/tuxroot/icons/tuxroot-48.png"

# Alpine ships Firefox ESR as /usr/bin/firefox-esr; the session autostart,
# the JWM root menu and Super-F all call plain "firefox"
cat > "$R/usr/bin/firefox" <<'EOF'
#!/bin/sh
# TuxRoot wrapper -- the distro ships Firefox ESR
exec /usr/bin/firefox-esr "$@"
EOF
chmod 755 "$R/usr/bin/firefox"

# Xorg: the 6.12 kernel has no KMS driver for generic hardware, so point X at
# the boot framebuffer (vesafb keeps GRUB's VBE mode -> /dev/fb0)
mkdir -p "$R/etc/X11"
cat > "$R/etc/X11/xorg.conf" <<'EOF'
# TuxRoot Xorg config -- framebuffer device on /dev/fb0 (vesafb/efifb)
Section "Files"
    FontPath "/usr/share/fonts/misc"
    FontPath "/usr/share/fonts/TTF"
EndSection

Section "Device"
    Identifier "TuxRoot GPU"
    Driver     "fbdev"
    Option     "fbdev"    "/dev/fb0"
    Option     "ShadowFB" "true"
EndSection

Section "Screen"
    Identifier "TuxRoot Screen"
    Device     "TuxRoot GPU"
    DefaultDepth 24
EndSection

Section "ServerFlags"
    Option "AutoBindGPU" "false"
EndSection
EOF

# udhcpc hook (used when a DHCP client applet is present): apply the lease
mkdir -p "$R/usr/share/udhcpc"
cat > "$R/usr/share/udhcpc/default.script" <<'EOF'
#!/bin/sh
# TuxRoot live udhcpc hook: apply the lease + write resolv.conf
case "$1" in
bound|renew)
    [ -n "$ip" ] || exit 0
    /sbin/ip addr flush dev "$interface" 2>/dev/null
    /sbin/ip addr add "${ip}/${subnet:-24}" dev "$interface" 2>/dev/null
    /sbin/ip link set "$interface" up 2>/dev/null
    [ -n "$router" ] && /sbin/ip route add default via "$router" 2>/dev/null
    {
        echo "# TuxRoot live -- written by udhcpc"
        for ns in $dns; do echo "nameserver $ns"; done
        [ -n "$domain" ] && echo "search $domain"
    } > /etc/resolv.conf
    ;;
deconfig)
    /sbin/ip addr flush dev "$interface" 2>/dev/null
    ;;
esac
exit 0
EOF
chmod 755 "$R/usr/share/udhcpc/default.script"

# kernel modules for the overlay boot path (overlayfs/squashfs/loop + deps)
log "installing kernel modules ($KVER)"
rm -rf "$MODINST"
make -s -C "$KBUILD" modules_install INSTALL_MOD_PATH="$MODINST" \
    > "$WORK/modinst.log" 2>&1 \
    || { tail -15 "$WORK/modinst.log"; die "modules_install failed"; }
DEPMOD=$(command -v depmod || echo /usr/sbin/depmod)
[ -x "$DEPMOD" ] || die "depmod not found (install kmod)"
"$DEPMOD" -b "$MODINST" "$KVER"
mkdir -p "$R/lib"
cp -a "$MODINST/lib/modules" "$R/lib/modules"
rm -rf "$R/lib/modules/$KVER/build"          # drop the source-tree symlink
[ -d "$R/lib/modules/$KVER/kernel/fs/overlayfs" ] \
    || die "overlay.ko missing from modules_install"
echo "modules installed: $(du -sh "$R/lib/modules" | cut -f1)"

# sanity: nothing may be missing before we pack 800 MB
for f in init tuxsplash splash/frames/frame-00.bmp etc/tuxroot-live \
         etc/X11/xorg.conf etc/init.d/sysinit etc/jwmrc etc/system.jwmrc \
         usr/bin/tuxroot-session usr/bin/tuxroot-live-desktop \
         usr/bin/tuxroot-live-session usr/share/tuxroot/live-xsession \
         usr/bin/tuxroot-installer usr/bin/tuxroot usr/bin/Xorg \
         usr/bin/jwm usr/bin/xcalc usr/bin/zenity; do
    [ -e "$R/$f" ] || die "rootfs is missing $f"
done
command -v "$R/usr/bin/firefox" >/dev/null 2>&1 || [ -x "$R/usr/bin/firefox" ] \
    || [ -e "$R/usr/lib/firefox/firefox" ] || die "no firefox binary in rootfs"

# --- 6. pack the rootfs: squashfs on the ISO + tiny overlay initramfs ----------
log "packing rootfs -> rootfs.sqfs (squashfs) + boot/initramfs.img (overlay stub)"
rm -rf "$WORK/apkcache"                      # keep this run's apk cache for rebuilds
if [ -d "$R/var/cache/apk" ]; then mv "$R/var/cache/apk" "$WORK/apkcache"; fi
rm -rf "$R/var/cache/misc" "$R/etc/apk/cache" 2>/dev/null || true
rm -rf "$R"/tmp/* "$R"/var/tmp/* 2>/dev/null || true
# squashfs lower layer (read-only; the live session's writes land on a tmpfs upper)
mksquashfs "$R" "$WORK/rootfs.sqfs" -noappend -comp gzip \
    -Xcompression-level 6 -b 1048576 -no-progress \
    > "$WORK/mksquashfs.log" 2>&1 \
    || { tail -15 "$WORK/mksquashfs.log"; die "mksquashfs failed"; }
SQFS_SIZE=$(stat -c %s "$WORK/rootfs.sqfs")
echo "rootfs.sqfs: $SQFS_SIZE bytes ($(du -h "$WORK/rootfs.sqfs" | cut -f1))"
[ "$SQFS_SIZE" -gt 100000000 ] || die "rootfs.sqfs looks too small ($SQFS_SIZE)"

# tiny initramfs: busybox + musl loader + the overlay-root script.
# The kernel unpacks ~2 MB instead of ~1.3 GB, mounts the ISO, loop-mounts
# the squashfs, layers tmpfs over it and switch_root's into /sbin/init.
IR=$WORK/initramfs
rm -rf "$IR"
for d in bin sbin lib dev proc sys etc run mnt var/log tuxroot; do
    mkdir -p "$IR/$d"
done
[ -x "$R/bin/busybox" ] || die "rootfs has no busybox"
cp "$R/bin/busybox" "$IR/bin/busybox"
cp "$R/lib/ld-musl-x86_64.so.1" "$IR/lib/ld-musl-x86_64.so.1"
ln -sf ld-musl-x86_64.so.1 "$IR/lib/libc.musl-x86_64.so.1"
ln -sf busybox "$IR/bin/sh"
# busybox is multi-call: expose the applets /init + overlayroot need
for a in mkdir mknod mount umount poweroff switch_root run-init setsid touch \
         ls cat grep echo rm mv sed awk tr head sh insmod depmod grep sleep; do
    ln -sf busybox "$IR/bin/$a"
done
cp "$R/bin/busybox" "$IR/sbin/init"
cp "$R/lib/ld-musl-x86_64.so.1" "$IR/sbin/libc.musl-x86_64.so.1"
ln -sf /bin/busybox "$IR/sbin/busybox"
for a in switch_root run-init poweroff halt reboot; do
    ln -sf /bin/busybox "$IR/sbin/$a"
done
cp "$R/etc/passwd" "$IR/etc/passwd" 2>/dev/null || true
cp "$R/etc/hosts"  "$IR/etc/hosts"  2>/dev/null || true
: > "$IR/etc/tuxroot-live"
chmod 644 "$IR/etc/tuxroot-live"
install -m755 "$REPO/initramfs/overlay-init"      "$IR/init"
install -m755 "$REPO/initramfs/overlay-init.d/overlayroot" "$IR/sbin/overlayroot"
# ship the boot-critical modules INSIDE the initramfs: isofs is needed to
# mount the ISO that carries everything else, loop+squashfs+overlay to mount
# the rootfs.  (~600 KB; the full tree rides on the ISO under /tuxroot/modules)
mkdir -p "$IR/tuxroot/modules"
for m in fs/isofs/isofs.ko drivers/block/loop.ko fs/squashfs/squashfs.ko \
         fs/overlayfs/overlay.ko; do
    ko=$(find "$MODINST/lib/modules/$KVER/kernel" -path "*/$m" | head -1)
    [ -n "$ko" ] || die "boot module missing from modules_install: $m"
    install -D -m644 "$ko" "$IR/tuxroot/modules/$m"
done
( cd "$IR" && find . -print0 | cpio --null -o -H newc --quiet 2>/dev/null \
    | python3 "$REPO/build/cpio-rootify.py" 2>/dev/null \
    | gzip -1 > "$WORK/initramfs.img" )
gzip -t "$WORK/initramfs.img" || die "initramfs.img failed gzip integrity"
echo "initramfs.img: $(du -h "$WORK/initramfs.img" | cut -f1) (overlay stub)"

# --- 7. ISO tree ----------------------------------------------------------------
log "assembling ISO tree"
mkdir -p "$ISO"
cp -a "$WORK/skel/boot" "$ISO/boot"
cp -a "$WORK/skel/efi"  "$ISO/efi"
cp -a "$WORK/skel/efi.img" "$ISO/efi.img"
cp -a "$WORK/skel/System"  "$ISO/System"
cp -a "$WORK/skel/mach_kernel" "$ISO/mach_kernel"
# the skeleton came out of the ISO read-only; make the tree editable again
chmod -R u+wX "$ISO" 2>/dev/null || true
rm -f "$ISO/boot.catalog"
cp "$WORK/initramfs.img" "$ISO/boot/initramfs.img"
chmod 644 "$ISO/boot/initramfs.img"
# the rootfs rides along on the ISO as a squashfs image the initramfs mounts
mkdir -p "$ISO/tuxroot"
cp "$WORK/rootfs.sqfs" "$ISO/tuxroot/rootfs.sqfs"
chmod 644 "$ISO/tuxroot/rootfs.sqfs"
# the kernel modules must be reachable from the initramfs (it insmods
# overlayfs/squashfs/loop before switch_root) -- ship the tiny set there too
mkdir -p "$ISO/tuxroot/modules"
cp -a "$MODINST/lib/modules/$KVER" "$ISO/tuxroot/modules/" 2>/dev/null || true
rm -rf "$ISO/tuxroot/modules/$KVER/build"
chmod -R a+rX "$ISO/tuxroot/modules" 2>/dev/null || true
# boot/vmlinuz is the demo ISO's verified bzImage, copied with the skeleton

cat > "$ISO/boot/grub/grub.cfg" <<'EOF'
# ============================================================================
#  TuxRoot Linux 1.0 "Emperor" -- GRUB boot menu (full build)
# ----------------------------------------------------------------------------
#  The custom theme docks the menu over the Tux logo splash
#  (branding/grub/theme/splash.png).
#
#  Kernel command line knobs understood by /init:
#     mode=text|tour|install|desktop|verbose
#     tuxroot.root=/dev/XXX      real root device (production installs)
#     tuxroot.autostart=desktop  boot straight into the graphical desktop
# ============================================================================

set timeout=6
set default=0

# themes only render on the graphical terminal -- force gfxterm + the PNG
# reader (png.mod registers the bitmap reader; nothing loads it by itself).
# NB: use the VBE video driver, NOT all_video/bochs -- the bochs driver pokes
# the LFB directly and leaves the VBE info block in text mode, so the kernel's
# vesafb finds no framebuffer and /dev/fb0 never appears (no boot splash).
insmod vbe
insmod gfxterm
insmod png
terminal_output gfxterm

# hand the graphics mode to the kernel so vesafb keeps it -> /dev/fb0
set gfxmode=1024x768x32,1024x768,800x600x32,800x600,640x480x32,auto
set gfxpayload=keep

set theme=$prefix/themes/tuxroot/theme.txt

# dual console: VGA (for splash + screenshots) and serial (for headless/CI)
set tuxroot_console="console=tty0 console=ttyS0,115200"

menuentry "TuxRoot Linux 1.0  (text system)" {
    linux /boot/vmlinuz $tuxroot_console mode=text quiet
    initrd /boot/initramfs.img
}

menuentry "TuxRoot Desktop  (X + JWM + Firefox + Calculator)" {
    linux /boot/vmlinuz $tuxroot_console mode=desktop quiet
    initrd /boot/initramfs.img
}

menuentry "TuxRoot Installer  (graphical zenity wizard)" {
    linux /boot/vmlinuz $tuxroot_console mode=install quiet
    initrd /boot/initramfs.img
}

menuentry "TuxRoot guided demo tour  (automatic)" {
    linux /boot/vmlinuz $tuxroot_console mode=tour quiet
    initrd /boot/initramfs.img
}

menuentry "TuxRoot Linux  (verbose boot)" {
    linux /boot/vmlinuz $tuxroot_console mode=verbose
    initrd /boot/initramfs.img
}

menuentry "Reboot" {
    reboot
}

menuentry "Firmware setup / boot menu" {
    exit
}
EOF

STAMP=$(date -u +%Y-%m-%d-%H-%M-%S)
mkdir -p "$ISO/.disk"
: > "$ISO/.disk/${STAMP}-00.uuid"

# --- 8. burn the ISO ------------------------------------------------------------
log "building ISO (xorriso: El Torito BIOS + UEFI)"
rm -f "$OUT"
xorriso -as mkisofs -o "$OUT" -V 'TUXROOT_1_0' \
    --protective-msdos-label \
    -b '/boot/grub/i386-pc/eltorito.img' -c '/boot.catalog' \
    -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
    -eltorito-alt-boot -e '/efi.img' -no-emul-boot -boot-load-size 5760 \
    "$ISO" > "$WORK/xorriso.log" 2>&1 \
    || { tail -20 "$WORK/xorriso.log"; die "xorriso failed"; }
ls -la "$OUT"

# --- 9. verify what we just shipped ----------------------------------------------
log "verifying the ISO"
NBOOT=$(xorriso -indev "$OUT" -find /boot -type f 2>/dev/null | wc -l)
[ "$NBOOT" -gt 500 ] || die "ISO is missing GRUB modules ($NBOOT files under /boot)"
xorriso -indev "$OUT" -osirrox on -extract /boot/initramfs.img "$WORK/verify.img" \
    >/dev/null 2>&1 || die "cannot extract initramfs.img back out of the ISO"
gzip -t "$WORK/verify.img" || die "extracted initramfs failed gzip integrity"
V=$(gunzip -c "$WORK/verify.img" | cpio -t --quiet 2>/dev/null)
echo "ISO initramfs entries: $(printf '%s\n' "$V" | wc -l)"
for f in init sbin/overlayroot bin/busybox lib/ld-musl-x86_64.so.1 \
         etc/tuxroot-live; do
    printf '%s\n' "$V" | { grep -qxF "$f" || grep -qxF "./$f"; } \
        || die "ISO initramfs is missing $f"
done
# uid/gid must be 0 everywhere (the sandbox builds as uid 1000);
# cpio -tv columns: 1=mode 2=nlink 3=owner 4=group
BADUID=$(gunzip -c "$WORK/verify.img" | cpio -tv --quiet 2>/dev/null \
         | awk '$3 != "root" || $4 != "root"' | head -3)
[ -z "$BADUID" ] || { echo "$BADUID"; die "non-root ownership in initramfs"; }
rm -f "$WORK/verify.img"
# the squashfs must extract back out and contain the whole desktop
xorriso -indev "$OUT" -osirrox on -extract /tuxroot/rootfs.sqfs "$WORK/verify.sqfs" \
    >/dev/null 2>&1 || die "cannot extract rootfs.sqfs back out of the ISO"
unsquashfs -stat -o 0 "$WORK/verify.sqfs" >/dev/null 2>&1 \
    || die "extracted rootfs.sqfs is not a valid squashfs"
rm -f "$WORK/verify.sqfs"

log "DONE"
echo "  full ISO : $OUT"
echo "  size     : $(du -h "$OUT" | cut -f1)"
echo "  boot it  : MEM=2048 sh demo/qemu-run.sh $OUT /tmp/tuxroot-full"
echo "  then     : QEMU_MON_PORT=4444 bash demo/qemu-ctl.sh shot out.png"