#!/usr/bin/env python3
"""split-cpio.py -- extract a subset of a newc cpio archive (streaming).

usage: split-cpio.py IN.cpio.gz OUT.cpio.gz TOP1,TOP2,...
Keeps every entry whose first path component is in the list (plus "." and
".." style entries), then appends a trailer.  Used to bisect which part of
a rootfs archive breaks the kernel initramfs unpacker.
"""
import gzip
import sys


def main() -> int:
    src, dst, keep = sys.argv[1], sys.argv[2], set(sys.argv[3].split(","))
    keep.add(".")
    fi = gzip.open(src, "rb")
    fo = gzip.open(dst, "wb", compresslevel=6)
    n = 0

    def rd(f, k):
        buf = b""
        while len(buf) < k:
            c = f.read(k - len(buf))
            if not c:
                return buf
            buf += c
        return buf

    while True:
        h = rd(fi, 110)
        if len(h) < 110 or h[:6] not in (b"070701", b"070702"):
            break
        ns = int(h[94:102], 16)
        fs = int(h[54:62], 16)
        mode = int(h[6:14], 16)
        name = rd(fi, ns)
        npad = (4 - ((110 + ns) % 4)) % 4
        dpad = (4 - (fs % 4)) % 4
        np_ = rd(fi, npad)
        data = rd(fi, fs) if fs else b""
        dp_ = rd(fi, dpad)
        if name == b"TRAILER!!!\x00":
            fo.write(h + name + np_ + dp_)
            break
        # names carry no "./" prefix (GNU cpio strips it) and DO carry the
        # trailing NUL -- strip it before splitting, else bare top-level
        # names ("init", "etc", ...) never match
        nm = name[:-1] if name.endswith(b"\0") else name
        path = nm.decode("utf-8", "replace") or "."
        isdir = (mode & 0o170000) == 0o040000
        # keep entries equal to a prefix or living under it, plus any
        # directory that is a proper ancestor of a kept prefix (so the
        # subset still has its parent dirs)
        hit = any(path == p or path.startswith(p + "/") for p in keep)
        if not hit and isdir:
            hit = any(p.startswith(path + "/") for p in keep)
        if hit:
            fo.write(h + name + np_ + data + dp_)
            n += 1
    fo.close()
    sys.stderr.write("split-cpio: kept %d entries\n" % n)
    return 0


if __name__ == "__main__":
    sys.exit(main())