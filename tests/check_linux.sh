#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
script="$root/linux/ac-power-return.sh"
bash -n "$script"
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT
mkdir -p "$sandbox/devices/ACPI000E:00"
sed "s|/sys/bus/platform/devices/|$sandbox/devices/|" "$script" > "$sandbox/probe.sh"
printf '0xb7\n' > "$sandbox/devices/ACPI000E:00/caps"
if bash "$sandbox/probe.sh" probe; then
    printf '%s\n' 'A device lacking AC wake from S5 was accepted.' >&2
    exit 1
fi
printf '0x77\n' > "$sandbox/devices/ACPI000E:00/caps"
bash "$sandbox/probe.sh" probe | grep -F 'AC-and-DC-timers=1 S5-on-AC=1'
