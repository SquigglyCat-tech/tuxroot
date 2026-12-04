#!/bin/sh
# boot-probe.sh -- boot a candidate initramfs with the TuxRoot kernel and
# report whether the kernel unpacker accepted it.
#   usage: boot-probe.sh <initramfs.img> <logtag>
# verdicts:  UNPACK-OK   -> kernel finished unpacking (ran /init or said
#                            "No init found" / "Run /init")
#            WRITE-ERROR -> "Initramfs unpacking failed: write error"
set -u
IMG="$1"
TAG="$2"
LOG="/tmp/ktest/$TAG.log"
rm -f "$LOG"
timeout 100 qemu-system-x86_64 \
    -kernel /tmp/ktest/vmlinuz -initrd "$IMG" \
    -append "console=ttyS0,115200" -m "${MEM:-1536}" \
    -display none -serial "file:$LOG" -no-reboot >/dev/null 2>&1
if grep -q 'write error' "$LOG"; then
    echo "$TAG: WRITE-ERROR"
elif grep -qE 'Run /init|No init found' "$LOG"; then
    echo "$TAG: UNPACK-OK"
else
    echo "$TAG: UNKNOWN (no verdict marker)"
fi