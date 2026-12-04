#!/bin/sh
# ==========================================================================
#  make-splash.sh -- regenerate GRUB splash + framebuffer splash frames
# --------------------------------------------------------------------------
#  Inputs : branding/logo-cut.png        (transparent-background Tux)
#  Outputs: branding/grub/theme/splash.png            1024x768 PNG (GRUB)
#           branding/framebuffer/frames/frame-*.bmp   1024x768 24-bit BMP
#           (animated progress bar, read by initramfs/tuxsplash)
#
#  Run from the tuxroot repo root:  sh branding/make-splash.sh
# ==========================================================================
set -eu
cd "$(dirname "$0")/.."

W=1024 H=768
LOGO=branding/logo-cut.png
[ -f "$LOGO" ] || { echo "missing $LOGO" >&2; exit 1; }

mkdir -p branding/grub/theme branding/framebuffer/frames

# ---------------------------------------------------------------- GRUB splash
# white backdrop, penguin centred slightly high (menu docks over lower third)
magick -size ${W}x${H} xc:white \
    \( "$LOGO" -resize x400 \) \
    -gravity north -geometry +0+60 -composite \
    -type TrueColor -depth 8 -define png:color-type=2 \
    branding/grub/theme/splash.png
echo "wrote branding/grub/theme/splash.png"

# ------------------------------------------------------------ splash frames
# progress-bar geometry (same across frames; only the fill changes)
BAR_X=262 BAR_Y=668 BAR_W=500 BAR_H=28
TITLE_FONT=/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf
MONO_FONT=/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf

rm -f branding/framebuffer/frames/frame-*.bmp

# frame 00..100 in steps of 10 -> 11 frames, ~1.3 s per loop at 120 ms/frame
p=0
while [ "$p" -le 100 ]; do
    fill_w=$(( BAR_W * p / 100 ))
    out=$(printf "branding/framebuffer/frames/frame-%02d.bmp" "$p")

    magick -size ${W}x${H} xc:white \
        \( "$LOGO" -resize x460 \) \
        -gravity north -geometry +0+70 -composite \
        -font "$TITLE_FONT" -pointsize 34 -fill "#1c2733" \
        -gravity north -annotate +0+585 "TuxRoot Linux 1.0  \"Emperor\"" \
        -font "$MONO_FONT"  -pointsize 20 -fill "#5f6b76" \
        -annotate +0+634 "Text-first. Tiny. Reliable." \
        -stroke "#9fb3c8" -strokewidth 2 -fill none \
        -draw "rectangle ${BAR_X},${BAR_Y} $(( BAR_X + BAR_W )),${BAR_Y}" \
        \( -size ${fill_w}x$(( BAR_H - 8 )) \
           gradient:"#63b3ff"-"#1b6fd8" \) \
        -geometry +$(( BAR_X + 4 ))+$(( BAR_Y + 4 )) -composite \
        -type TrueColor -depth 8 "$out"

    p=$(( p + 10 ))
done
echo "wrote $(ls branding/framebuffer/frames/frame-*.bmp | wc -l) frames"
