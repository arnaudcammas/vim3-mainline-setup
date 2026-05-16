#!/bin/bash
set +e
PW="${SUDO_PW:?set SUDO_PW=... in env}"
S(){ echo "$PW" | sudo -S "$@" 2>&1 | grep -v password; }

# Load snd-aloop (mirrors playback to capture device)
S modprobe snd-aloop
S bash -c 'echo snd-aloop > /etc/modules-load.d/snd-aloop.conf'

# Add a second mpd audio_output → Loopback,0,0
if ! grep -q "hw:Loopback" /etc/mpd.conf; then
    S bash -c 'cat >> /etc/mpd.conf <<EOF

audio_output {
    type        "alsa"
    name        "Loopback for projectM"
    device      "hw:Loopback,0,0"
    format      "44100:16:2"
    mixer_type  "none"
}
EOF'
fi
S systemctl restart mpd
sleep 2

# Ensure ALSA mixer routing still on
amixer -c 0 sset 'FRDDR_A SRC 1 EN' on            >/dev/null 2>&1
amixer -c 0 sset 'TDMOUT_A SRC SEL' 'IN 0'        >/dev/null 2>&1
amixer -c 0 sset 'TDMOUT_A Gain Enable' on        >/dev/null 2>&1
amixer -c 0 sset 'TDMOUT_A Lane 0' 100%           >/dev/null 2>&1
amixer -c 0 sset 'TOHDMITX' on                    >/dev/null 2>&1
amixer -c 0 sset 'TOHDMITX I2S SRC' 'I2S A'       >/dev/null 2>&1
mpc play >/dev/null 2>&1
echo "Playlist: $(mpc playlist | wc -l) tracks; now playing: $(mpc current 2>/dev/null | head -c 80)"

# Set default ALSA capture to Loopback,1,0 (the mirror side)
cat > /home/paul/.asoundrc <<EOF
pcm.!default {
    type asym
    playback.pcm "hw:0,0"
    capture.pcm "hw:Loopback,1,0"
}
EOF

# Launch projectM via lv-tool, fullscreen
pkill -f lv-tool 2>/dev/null
sleep 1
export DISPLAY=:0
export XAUTHORITY=/run/user/1001/lightdm/xauthority
setsid lv-tool-0.4 -a projectM -i alsa -D 1920x1080 -f 30 \
    > /tmp/lv.log 2>&1 </dev/null &
disown
sleep 4
echo "lv-tool processes: $(pgrep -af lv-tool | head -1)"
echo "--- lv-tool log ---"
tail -10 /tmp/lv.log
