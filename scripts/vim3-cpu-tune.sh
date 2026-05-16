#!/bin/bash
# Apply thermal-friendly CPU settings on VIM3 (A311D: cpu0-3 = A53 little, cpu4-5 = A73 big)
set -e
for cpu in /sys/devices/system/cpu/cpu[0-9]*/cpufreq; do
    echo schedutil > "$cpu/scaling_governor" 2>/dev/null || true
done
# Little cluster: cap to 1.608GHz (one notch below 1.8GHz max)
for c in 0 1 2 3; do
    echo 1608000 > "/sys/devices/system/cpu/cpu$c/cpufreq/scaling_max_freq" 2>/dev/null || true
done
# Big cluster: cap to 1.8GHz (well below 2.208GHz max — A311D w/o heatsink overheats fast)
for c in 4 5; do
    echo 1800000 > "/sys/devices/system/cpu/cpu$c/cpufreq/scaling_max_freq" 2>/dev/null || true
done
