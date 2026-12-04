#!/usr/bin/env python3
# ==========================================================================
#  cpio-rootify.py -- rewrite a newc cpio stream so every file is root-owned
# --------------------------------------------------------------------------
#  The build sandbox runs as an unprivileged user, so apk/cpio record
#  uid/gid 1000 in the archive.  The kernel unpacks the initramfs as root
#  and keeps the stored ids -- setuid binaries and ownership checks would
#  break.  This filter rewrites the uid/gid fields (newc offsets 22/30) to
#  zero while streaming; modes (incl. setuid bits), device nodes, hardlinks
#  and symlinks pass through untouched.
#
#  Stream layout (GNU cpio newc, also what the kernel initramfs unpacker
#  expects) -- every field is consumed AND emitted verbatim, only the
#  header's uid/gid change:
#
#     [110-byte header][name][pad: (hdr+name) -> 4][data][pad: data -> 4]
#
#  Pitfall this file exists to avoid: the padding after the name is part
#  of the stream.  Reading file data immediately after the name (without
#  skipping that padding) desynchronises the whole archive.
#
#  Usage:  cpio -o -H newc | cpio-rootify.py | gzip -9n > initramfs.img
# ==========================================================================
import sys


def pad4(n: int) -> bytes:
    return b"\0" * ((4 - (n % 4)) % 4)


def main() -> int:
    inp = sys.stdin.buffer
    out = sys.stdout.buffer
    entries = 0
    while True:
        hdr = inp.read(110)
        if len(hdr) < 110:
            if hdr:
                out.write(hdr)              # truncated tail: pass through
            break
        if hdr[:6] not in (b"070701", b"070702"):
            out.write(hdr)                  # not newc: pass through
            continue
        namesize = int(hdr[94:102], 16)
        filesize = int(hdr[54:62], 16)
        namepad = pad4(110 + namesize)      # (header + name) -> 4-byte bound
        datapad = pad4(filesize)            # data -> 4-byte bound
        # uid at newc offset 22, gid at offset 30 (8 hex chars each)
        new_hdr = hdr[:22] + b"00000000" + hdr[30:]
        new_hdr = new_hdr[:30] + b"00000000" + new_hdr[38:]
        out.write(new_hdr)
        out.write(inp.read(namesize))       # name (incl. trailing NUL)
        out.write(inp.read(len(namepad)))   # the stream's name padding
        if filesize:
            out.write(inp.read(filesize))
            out.write(inp.read(len(datapad)))
        entries += 1
    sys.stderr.write("cpio-rootify: %d entries -> uid/gid 0\n" % entries)
    return 0


if __name__ == "__main__":
    sys.exit(main())