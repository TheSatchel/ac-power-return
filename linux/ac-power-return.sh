#!/usr/bin/env bash
# Arm the standard ACPI wake alarm on machines that advertise AC wake from S5.
set -euo pipefail
shopt -s nullglob

die() { printf '%s\n' "$*" >&2; exit 1; }
action=${1:-probe}
case "$action" in
    probe|arm|cancel) ;;
    *) die 'Usage: ac-power-return.sh [probe|arm|cancel]' ;;
esac

supported=()
for device in /sys/bus/platform/devices/ACPI000E:*; do
    [[ -r "$device/caps" ]] || continue
    caps=$(<"$device/caps")
    [[ "$caps" =~ ^0x[[:xdigit:]]+$ ]] || die "Unexpected capability format: $caps"
    if (( (caps & 0x43) == 0x43 )); then supported+=("$device"); fi
    printf '%s caps=%s AC-and-DC-timers=%s S5-on-AC=%s\n' \
        "${device##*/}" "$caps" "$(( (caps & 3) == 3 ))" "$(( (caps >> 6) & 1 ))"
done
if [[ "$action" == probe ]]; then
    (( ${#supported[@]} > 0 )) || die 'No active ACPI Time and Alarm device advertises AC-conditional S5 wake.'
    exit 0
fi

(( EUID == 0 )) || die 'Run this command as root.'
(( ${#supported[@]} == 1 )) || die 'Expected one ACPI Time and Alarm device with AC-conditional S5 wake.'
device=${supported[0]}
exec 9>/run/ac-power-return.lock
flock -n 9 || die 'Another request is in progress.'

state_file=/run/ac-power-return.state
if [[ "$action" == cancel ]]; then
    [[ -f "$state_file" ]] || die 'No AC Power Return timer was armed in this Linux session.'
    mapfile -t saved < "$state_file"
    [[ "${saved[0]:-}" == "$device" ]] || die 'The recorded timer belongs to a different ACPI device.'
    [[ $(<"$device/ac_policy") == 2 ]] || die 'The timer policy changed after arming.'
    printf '%s\n' disabled > "$device/ac_alarm"
    printf '%s\n' "${saved[1]}" > "$device/ac_policy"
    rm -- "$state_file"
    printf '%s\n' 'AC power-on alarm cancelled.'
    exit 0
fi

[[ ! -e "$state_file" ]] || die 'Cancel the existing AC Power Return timer before arming a new one.'
external_supply=0
for source in /sys/class/power_supply/*; do
    [[ -r "$source/type" && -r "$source/online" ]] || continue
    [[ $(<"$source/type") != Battery ]] || continue
    external_supply=1
    [[ $(<"$source/online") == 0 ]] || die 'Disconnect external power before arming.'
done
(( external_supply )) || die 'Could not confirm the external power state.'
[[ $(<"$device/ac_alarm") == disabled && $(<"$device/dc_alarm") == disabled ]] ||
    die 'An existing ACPI alarm is active.'

previous_policy=$(<"$device/ac_policy")
printf '%s\n' "$device" "$previous_policy" > "$state_file"
rollback() {
    printf '%s\n' disabled > "$device/ac_alarm"
    printf '%s\n' "$previous_policy" > "$device/ac_policy"
    rm -- "$state_file"
}
trap rollback EXIT
printf '%s\n' 2 > "$device/ac_policy"
printf '%s\n' 12 > "$device/ac_alarm"
[[ $(<"$device/ac_policy") == 2 && $(<"$device/ac_alarm") != disabled ]] ||
    die 'Could not verify the AC alarm.'
trap - EXIT
printf '%s\n' 'AC power-on alarm armed. Shut down with systemctl poweroff and keep AC disconnected until the machine is off.'
