#!/bin/sh
# ==========================================================================
#  qemu-run.sh -- headless demo-ISO runner with screenshot support
# --------------------------------------------------------------------------
#  Starts QEMU with:
#    * VGA std  (so the GRUB splash + framebuffer splash are visible to
#                QEMU's screendump)
#    * serial   (captured to a log file)
#    * HMP monitor on tcp:4444 (see qemu-ctl.sh for sendkey/screendump)
#
#  Usage: qemu-run.sh [iso] [logdir]     (default: demo ISO, /tmp/tuxroot-run)
#  Env:   MEM=<MiB>        guest RAM   (default 512; the full ISO wants 2048)
#         QEMU_MON_PORT    HMP port    (default 4444)
#  Any extra arguments are passed through to qemu-system-x86_64.
# ==========================================================================
set -eu

ISO="${1:-$(cd "$(dirname "$0")" && pwd)/tuxroot-1.0-demo-amd64.iso}"
LOGDIR="${2:-/tmp/tuxroot-run}"
MONPORT="${QEMU_MON_PORT:-4444}"
MEM="${MEM:-512}"
if [ $# -ge 2 ]; then shift 2; elif [ $# -eq 1 ]; then shift 1; fi

[ -f "$ISO" ] || { echo "ISO not found: $ISO" >&2; exit 1; }
mkdir -p "$LOGDIR"

echo "QEMU: $ISO"
echo "serial log : $LOGDIR/serial.log"
echo "monitor    : tcp:127.0.0.1:$MONPORT   (use qemu-ctl.sh)"
echo

exec qemu-system-x86_64 \
    -cdrom "$ISO" -boot d \
    -m "$MEM" -vga std \
    -display none \
    -serial "file:$LOGDIR/serial.log" \
    -monitor "tcp:127.0.0.1:$MONPORT,server,nowait" \
    -no-reboot "$@"
