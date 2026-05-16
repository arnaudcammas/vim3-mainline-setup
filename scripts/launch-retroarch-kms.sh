#!/bin/bash
# Launch RetroArch in KMS/DRM mode (panfrost direct, no Xorg).
# Uses --appendconfig to force video_driver=kms since CLI has no --video flag.
#
# Usage:
#   launch-retroarch-kms.sh                      # menu only
#   launch-retroarch-kms.sh <core> <rom>

set -e
TTY_NUM=3
X_TTY=7

# Build an override config that forces KMS.
OVERRIDE=/tmp/retroarch-kms-override.cfg
cat > "$OVERRIDE" <<EOF
video_driver = "kms"
video_fullscreen = "true"
input_driver = "udev"
input_joypad_driver = "udev"
EOF

if [ $# -eq 0 ]; then
    RA_ARGS=( --appendconfig "$OVERRIDE" --fullscreen --menu )
elif [ $# -eq 2 ]; then
    RA_ARGS=( --appendconfig "$OVERRIDE" --fullscreen --libretro "$1" "$2" )
else
    echo "Usage: $0                       # menu only" >&2
    echo "       $0 <core_path> <rom_path>" >&2
    exit 1
fi

exec sudo openvt -c "$TTY_NUM" -f -s -w -- \
    runuser -u paul -- \
        env MESA_LOADER_DRIVER_OVERRIDE=panfrost \
            HOME=/home/paul \
            XDG_RUNTIME_DIR=/run/user/1001 \
            /usr/bin/retroarch "${RA_ARGS[@]}"

sudo chvt "$X_TTY"
