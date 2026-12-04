#!/bin/sh
# ==========================================================================
#  build-iso.sh -- assemble the TuxRoot text-first demo ISO (~35 MB)
# --------------------------------------------------------------------------
#  Boot chain produced (every step verified in QEMU):
#
#    El Torito BIOS  ->  boot/grub/i386-pc/eltorito.img   (grub-mkrescue)
#    El Torito UEFI  ->  efi.img + efi/boot/bootx64.efi   (grub-mkrescue)
#    GRUB menu       ->  bootloader/grub/grub.cfg + custom Tux theme
#    kernel          ->  build/demo/linux-6.12.120 (docs/BUILD.md section 1)
#    initramfs       ->  monolithic: static busybox + /init + tuxsplash
#                        + splash frames + /etc overlay + tuxroot scripts
#
#  Inputs (build these first -- docs/BUILD.md sections 1-2):
#    BZIMAGE   build/demo/linux-6.12.120/arch/x86/boot/bzImage
#    BUSYBOX   build/demo/busybox-1.38.0/busybox        (must be static)
#    tuxsplash initramfs/tuxsplash/tuxsplash            (make -C ...)
#  For testing against already-built artifacts you can override:
#    BZIMAGE=/path/to/vmlinuz BUSYBOX=/path/to/busybox sh build-iso.sh
#
#  Host tools: grub-pc-bin, grub-efi-amd64-bin, mtools, xorriso,
#              cpio (GNU), gzip, python3, make/gcc (for tuxsplash)
#
#  Output: demo/tuxroot-1.0-demo-amd64.iso
#
#  Reconstruction note (2026-12-04): this builder was rebuilt from the
#  shipped demo ISO's own manifest and the boot-chain recipe shared with
#  build/build-full.sh after the original copy was lost in a sandbox
#  recycle.  The four applet placement lists below are the exact snapshot
#  of the shipped image's layout (busybox 1.38.0, 413 applets).
# ==========================================================================
REPO=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
WORK=$REPO/build/demo/work
R=$WORK/rootfs                 # monolithic rootfs -> becomes the initramfs
T=$WORK/src                    # content tree merged into the grub-mkrescue ISO
OUT=$REPO/demo/tuxroot-1.0-demo-amd64.iso
BZIMAGE=${BZIMAGE:-$REPO/build/demo/linux-6.12.120/arch/x86/boot/bzImage}
BUSYBOX=${BUSYBOX:-$REPO/build/demo/busybox-1.38.0/busybox}
TUXSPLASH=$REPO/initramfs/tuxsplash/tuxsplash

log() { printf '==> %s\n' "$*"; }
die() { printf 'build-iso: error: %s\n' "$*" >&2; exit 1; }

# --- 0. gates ---------------------------------------------------------------
[ -f "$BZIMAGE" ] || die "kernel bzImage not found ($BZIMAGE) -- build it first; commands in docs/BUILD.md section 1"
[ -x "$BUSYBOX" ] || die "static busybox not found ($BUSYBOX) -- build it first; commands in docs/BUILD.md section 2"
[ -x "$TUXSPLASH" ] || die "tuxsplash missing -- run: make -C initramfs/tuxsplash"
for t in cpio gzip python3 grub-mkrescue mformat mcopy xorriso install; do
    command -v "$t" >/dev/null 2>&1 || die "missing host tool: $t (see docs/BUILD.md prerequisites)"
done
[ -d /usr/lib/grub/i386-pc ] || die "GRUB i386-pc modules missing -- install grub-pc-bin"
[ -d /usr/lib/grub/x86_64-efi ] || die "GRUB x86_64-efi modules missing -- install grub-efi-amd64-bin"
log "inputs ok: kernel $(du -h "$BZIMAGE" | cut -f1), busybox $($BUSYBOX | head -1 | cut -d' ' -f1-3)"

rm -rf "$WORK"
mkdir -p "$R/bin" "$R/sbin" "$R/usr/bin" "$R/usr/sbin" "$T/boot/grub/themes/tuxroot/fonts"

# --- 1. busybox applets ------------------------------------------------------
# Layout mirrors the shipped demo ISO exactly: the real binary lives in
# bin/, every applet is a *relative* symlink (initramfs must not carry host
# paths), sbin/usr-bin/usr-sbin point two levels down at ../../bin/busybox.
install -m755 "$BUSYBOX" "$R/bin/busybox"

log "placing applets (bin/sbin/usr/bin/usr/sbin)"
while read -r a; do [ -n "$a" ] && ln -sf busybox "$R/bin/$a"; done <<'APPLETS_BIN'

arch
ash
base32
base64
cat
chattr
chgrp
chmod
chown
conspy
cp
cpio
cttyhack
date
dd
df
dmesg
dnsdomainname
dumpkmap
echo
ed
egrep
false
fatattr
fdflush
fgrep
fsync
getopt
grep
gunzip
gzip
hostname
hush
ionice
iostat
ipcalc
kbd_mode
kill
link
linux32
linux64
ln
login
ls
lsattr
lzop
makemime
mkdir
mknod
mktemp
more
mount
mountpoint
mpstat
mt
mv
netstat
nice
pidof
ping
ping6
pipe_progress
printenv
ps
pwd
reformime
resume
rev
rm
rmdir
rpm
run-parts
scriptreplay
sed
setarch
setpriv
setserial
sh
sleep
stat
stty
su
sync
tar
touch
true
umount
uname
usleep
vi
vmstat
watch
zcat

APPLETS_BIN
while read -r a; do [ -n "$a" ] && ln -sf ../bin/busybox "$R/sbin/$a"; done <<'APPLETS_SBIN'

acpid
adjtimex
arp
blkid
blockdev
bootchartd
depmod
devmem
fbsplash
fdisk
findfs
freeramdisk
fsck
fsck.minix
fstrim
getty
halt
hdparm
hwclock
ifconfig
ifdown
ifenslave
ifup
init
insmod
ip
ipaddr
iplink
ipneigh
iproute
iprule
iptunnel
klogd
loadkmap
logread
losetup
lsmod
makedevs
mdev
mkdosfs
mke2fs
mkfs.ext2
mkfs.minix
mkfs.vfat
mkswap
modinfo
modprobe
nameif
pivot_root
poweroff
raidautorun
reboot
rmmod
route
run-init
runlevel
setconsole
slattach
start-stop-daemon
sulogin
swapoff
swapon
switch_root
sysctl
syslogd
tunctl
udhcpc
uevent
vconfig
watchdog
zcip

APPLETS_SBIN
while read -r a; do [ -n "$a" ] && ln -sf ../../bin/busybox "$R/usr/bin/$a"; done <<'APPLETS_USRBIN'

[
[[
ascii
awk
basename
bc
beep
blkdiscard
bunzip2
bzcat
bzip2
cal
chpst
chrt
chvt
cksum
clear
cmp
comm
crc32
crontab
cryptpw
cut
dc
deallocvt
diff
dirname
dos2unix
dpkg
dpkg-deb
du
dumpleases
eject
env
envdir
envuidgid
expand
expr
factor
fallocate
fgconsole
find
flock
fold
free
ftpget
ftpput
fuser
getfattr
groups
hd
head
hexdump
hexedit
hostid
id
install
ipcrm
ipcs
killall
last
less
logger
logname
lpq
lpr
lsblk
lsof
lspci
lsscsi
lsusb
lzcat
lzma
man
md5sum
mesg
microcom
mkfifo
mkpasswd
nc
nl
nmeter
nohup
nproc
nsenter
nslookup
od
openvt
passwd
paste
patch
pgrep
pkill
pmap
printf
pscan
pstree
pwdx
readlink
realpath
renice
reset
resize
rpm2cpio
runsv
runsvdir
rx
script
seq
setfattr
setkeycodes
setsid
setuidgid
sha1sum
sha256sum
sha384sum
sha3sum
sha512sum
showkey
shred
shuf
smemcap
softlimit
sort
split
ssl_client
ssl_server
strings
sum
sv
svc
svok
tac
tail
taskset
tcpsvd
tee
telnet
test
tftp
time
timeout
top
tr
traceroute
traceroute6
tree
truncate
ts
tsort
tty
ttysize
udhcpc6
udpsvd
unexpand
uniq
unix2dos
unlink
unlzma
unshare
unxz
unzip
uptime
users
uudecode
uuencode
uuidgen
vlock
volname
w
wall
wc
wget
which
who
whoami
whois
xargs
xxd
xz
xzcat
yes

APPLETS_USRBIN
while read -r a; do [ -n "$a" ] && ln -sf ../../bin/busybox "$R/usr/sbin/$a"; done <<'APPLETS_USRSBIN'

add-shell
addgroup
adduser
arping
brctl
chat
chpasswd
chroot
crond
delgroup
deluser
dhcprelay
dnsd
ether-wake
fakeidentd
fbset
fdformat
fsfreeze
ftpd
httpd
i2cdetect
i2cdump
i2cget
i2cset
i2ctransfer
ifplugd
inetd
killall5
loadfont
lpd
mim
nanddump
nandwrite
nbd-client
nologin
ntpd
partprobe
popmaildir
powertop
rdate
rdev
readahead
readprofile
remove-shell
rtcwake
seedrng
sendmail
setfont
setlogcons
svlogd
telnetd
tftpd
ubiattach
ubidetach
ubimkvol
ubirename
ubirmvol
ubirsvol
ubiupdatevol
udhcpd

APPLETS_USRSBIN

# --- 2. TuxRoot files --------------------------------------------------------
# /init (PID 1): handles mode=text|tour|install|desktop|verbose; on the demo
# ISO the system is embedded in this initramfs, so it never switch_roots.
install -m755 "$REPO/initramfs/init" "$R/init"
ln -sf bin/busybox "$R/linuxrc"          # kernel fallback init= convention
# /etc: hostname, issue, motd, inittab (root autologin shells), profile,
# passwd/group/hosts/fstab, init.d/sysinit
cp -a "$REPO/initramfs/rootfs-overlay/etc" "$R/etc"
chmod 755 "$R/etc/init.d/sysinit"    # inittab executes it; repo copy is 644
# NO /etc/tuxroot-live here on purpose: that marker diverts /init into the
# full-image live branch instead of the embedded-demo branch.
# splash animator + its animation frames
install -m755 "$TUXSPLASH" "$R/tuxsplash"
mkdir -p "$R/splash/frames"
cp "$REPO"/branding/framebuffer/frames/frame-*.bmp "$R/splash/frames/"
# the seven TuxRoot files that ride in usr/bin next to the applets (real
# files, NOT symlinks -- the shipped demo ISO carries exactly these):
#   tuxroot ............ meta-command / text control panel
#   tuxroot-tour ....... guided demo tour (init mode=tour calls it)
#   tuxroot-install-text  text installer + --demo mode (init mode=install)
#   tuxroot-desktop / tuxroot-session ... graphical session helpers
#   desktop / installer ........ friendly wrappers around `tuxroot ...`
install -m755 "$REPO/system/tuxroot"                  "$R/usr/bin/tuxroot"
install -m755 "$REPO/system/tuxroot-tour"             "$R/usr/bin/tuxroot-tour"
install -m755 "$REPO/installer/tuxroot-install-text"  "$R/usr/bin/tuxroot-install-text"
install -m755 "$REPO/desktop/tuxroot-desktop"         "$R/usr/bin/tuxroot-desktop"
install -m755 "$REPO/desktop/tuxroot-session"         "$R/usr/bin/tuxroot-session"
install -m755 "$REPO/system/wrappers/desktop"         "$R/usr/bin/desktop"
install -m755 "$REPO/system/wrappers/installer"       "$R/usr/bin/installer"
for f in tuxroot tuxroot-tour tuxroot-install-text tuxroot-desktop \
         tuxroot-session desktop installer; do
    [ -x "$R/usr/bin/$f" ] || die "internal: usr/bin/$f not installed"
done

# --- 3. initramfs.img (monolithic, gzip -9n, root-owned) ----------------------
log "packing initramfs.img"
( cd "$R" && find . -print0 \
    | cpio --null -o -H newc --quiet 2>/dev/null \
    | python3 "$REPO/build/cpio-rootify.py" \
    | gzip -9n > "$WORK/initramfs.img" ) || die "initramfs packing failed"
gzip -t "$WORK/initramfs.img" || die "initramfs.img failed gzip integrity"
log "initramfs.img: $(du -h "$WORK/initramfs.img" | cut -f1) compressed, $(zcat "$WORK/initramfs.img" | cpio -t --quiet 2>/dev/null | wc -l) entries"

# --- 4. ISO content tree ------------------------------------------------------
# grub-mkrescue merges SOURCE files into the ISO it generates (modules,
# eltorito.img, efi.img, fonts, locales, .disk uuid all come from it).
install -m644 "$BZIMAGE"           "$T/boot/vmlinuz"
install -m644 "$WORK/initramfs.img" "$T/boot/initramfs.img"
install -m644 "$REPO/bootloader/grub/grub.cfg" "$T/boot/grub/grub.cfg"
install -m644 "$REPO/bootloader/grub/theme.txt" "$T/boot/grub/themes/tuxroot/theme.txt"
install -m644 "$REPO/branding/grub/theme/splash.png" "$T/boot/grub/themes/tuxroot/splash.png"
install -m644 "$REPO/branding/grub/theme/select.png" "$T/boot/grub/themes/tuxroot/select.png"
install -m644 "$REPO/bootloader/grub/fonts/text.pf2" "$T/boot/grub/themes/tuxroot/fonts/text.pf2"

# --- 5. burn the ISO ------------------------------------------------------------
log "burning ISO (grub-mkrescue: El Torito BIOS + UEFI)"
rm -f "$OUT"
grub-mkrescue -o "$OUT" "$T" > "$WORK/mkrescue.log" 2>&1 \
    || { tail -20 "$WORK/mkrescue.log"; die "grub-mkrescue failed"; }
[ -s "$OUT" ] || die "grub-mkrescue produced no output"

# --- 6. verify what we just shipped ----------------------------------------------
log "verifying the ISO"
V=$WORK/verify.img
xorriso -indev "$OUT" -osirrox on -extract /boot/initramfs.img "$V" >/dev/null 2>&1 \
    || die "cannot extract initramfs.img back out of the ISO"
gzip -t "$V" || die "extracted initramfs failed gzip integrity"
LIST=$(zcat "$V" | cpio -t --quiet 2>/dev/null)
for f in init linuxrc bin/busybox tuxsplash etc/inittab etc/profile \
         splash/frames/frame-00.bmp splash/frames/frame-100.bmp \
         usr/bin/tuxroot usr/bin/tuxroot-tour usr/bin/tuxroot-install-text \
         usr/bin/tuxroot-desktop usr/bin/tuxroot-session \
         usr/bin/desktop usr/bin/installer \
         sbin/init sbin/ifconfig usr/sbin/crond; do
    printf '%s\n' "$LIST" | { grep -qxF "$f" || grep -qxF "./$f"; } \
        || die "ISO initramfs is missing $f"
done
# the seven TuxRoot files must be real scripts, not busybox symlinks
TYPES=$(zcat "$V" | cpio -tv --quiet 2>/dev/null)
for f in tuxroot tuxroot-tour tuxroot-install-text tuxroot-desktop \
         tuxroot-session desktop installer; do
    printf '%s\n' "$TYPES" | grep -E "^-rwxr-xr-x .* usr/bin/$f$" >/dev/null \
        || die "usr/bin/$f is not a regular executable in the initramfs"
done
N=$(printf '%s\n' "$LIST" | wc -l)
[ "$N" -gt 400 ] || die "initramfs looks too small ($N entries -- applet lists stale?)"
# uid/gid must be 0 everywhere (the sandbox builds as uid 1000)
BADUID=$(zcat "$V" | cpio -tv --quiet 2>/dev/null \
         | awk '$3 != "root" && $3 != "0" {print; c++} END {exit c>0}' | head -3)
[ -z "$BADUID" ] || { echo "$BADUID"; die "non-root ownership in initramfs"; }
rm -f "$V"
# the boot chain files must be on the ISO
for f in boot/vmlinuz boot/grub/grub.cfg boot/grub/themes/tuxroot/theme.txt \
         boot/grub/themes/tuxroot/splash.png boot/grub/i386-pc/eltorito.img \
         efi.img efi/boot/bootx64.efi; do
    xorriso -indev "$OUT" -find "/$f" 2>/dev/null | grep -q "'/$f'" \
        || die "ISO is missing /$f"
done
SZ=$(stat -c %s "$OUT" 2>/dev/null || wc -c < "$OUT")
[ "$SZ" -gt 25000000 ] && [ "$SZ" -lt 80000000 ] \
    || die "ISO size looks wrong ($SZ bytes; expected ~35 MB)"

log "DONE"
echo "  demo ISO : $OUT"
echo "  size     : $(du -h "$OUT" | cut -f1)"
echo "  boot it  : qemu-system-x86_64 -cdrom demo/tuxroot-1.0-demo-amd64.iso -m 512 -vga std"
echo "  headless : sh demo/qemu-run.sh demo/tuxroot-1.0-demo-amd64.iso /tmp/tuxroot-demo"
