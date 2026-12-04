#!/bin/bash
# ==========================================================================
#  qemu-ctl.sh -- talk to a running QEMU HMP monitor (tcp 127.0.0.1:4444)
# --------------------------------------------------------------------------
#  usage:
#    qemu-ctl.sh key <qemu-key>...     e.g.  key down   /  key ret
#    qemu-ctl.sh shot <file.png>       screendump VGA -> PNG
#    qemu-ctl.sh raw "<hmp command>"   anything else
# ==========================================================================
set -u
PORT="${QEMU_MON_PORT:-4444}"

send_hmp() {
    # open a fresh telnet connection, drop the banner, send one command
    exec 3<>"/dev/tcp/127.0.0.1/$PORT" || { echo "cannot reach monitor on :$PORT" >&2; return 1; }
    timeout 0.4 head -c 4096 <&3 >/dev/null 2>&1   # banner
    printf '%s\n' "$1" >&3
    timeout 0.4 cat <&3 >/dev/null 2>&1 || true
    exec 3<&- 3>&-
}

case "${1:-}" in
    key)
        shift
        send_hmp "sendkey $*" ;;
    shot)
        OUT="${2:?usage: qemu-ctl.sh shot <file.png>}"
        PPM="${OUT%.*}.ppm"
        send_hmp "screendump $PPM"
        sleep 0.4
        if [ -f "$PPM" ]; then
            magick "$PPM" "$OUT" && rm -f "$PPM" && echo "saved $OUT"
        else
            echo "screendump failed" >&2; exit 1
        fi ;;
    raw)
        shift; send_hmp "$*" ;;
    *)
        sed -n '2,12p' "$0"; exit 2 ;;
esac
