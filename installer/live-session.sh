#!/bin/sh
# ==========================================================================
#  tuxroot-live-session -- boot entry "TuxRoot Graphical Installer"
#  (full build): live autologin -> startx -> JWM -> installer wizard on top.
# ==========================================================================
export TUXROOT_LIVE=1
export TUXROOT_ALLOW_ROOT_X=1
export TUXROOT_NO_BROWSER=1        # keep RAM for the installer

if ! command -v startx >/dev/null 2>&1 || ! command -v jwm >/dev/null 2>&1; then
    echo "X stack missing in this image -- cannot start graphical installer" >&2
    exit 1
fi

exec startx /usr/share/tuxroot/live-xsession
