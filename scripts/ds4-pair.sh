#!/bin/bash
# Single bluetoothctl session: scan + pair + trust + connect.
# Run *while* DS4 is double-blinking (pairing mode).
MAC=70:20:84:DF:40:60

# Reset state
sudo hciconfig hci0 reset 2>/dev/null
sleep 1
bluetoothctl --timeout 1 remove "$MAC" >/dev/null 2>&1

bluetoothctl <<EOF
power on
agent NoInputNoOutput
default-agent
scan on
EOF

# Give scan a moment to discover, then pair
sleep 4
bluetoothctl pair "$MAC"
sleep 1
bluetoothctl trust "$MAC"
bluetoothctl connect "$MAC"
bluetoothctl --timeout 1 scan off >/dev/null
sleep 2
echo "--- result ---"
bluetoothctl info "$MAC" | grep -E "Paired|Trusted|Connected"
echo "--- input devices ---"
ls /dev/input/event*
cat /proc/bus/input/devices | grep -B1 -A4 -i "wireless\|sony"
