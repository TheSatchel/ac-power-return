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

mkdir -p "$sandbox/mock-bin"
cat > "$sandbox/mock-bin/curl" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
while [[ "$1" != -o ]]; do shift; done
cp "$AC_POWER_RETURN_TEST_PAYLOAD" "$2"
MOCK
chmod +x "$sandbox/mock-bin/curl"
export PATH="$sandbox/mock-bin:$PATH"
export AC_POWER_RETURN_TEST_PAYLOAD="$script"
export AC_POWER_RETURN_BIN_DIR="$sandbox/user-bin"
bash "$root/docs/install.sh"
cmp "$script" "$AC_POWER_RETURN_BIN_DIR/ac-power-return"
bash "$root/docs/install.sh" | grep 'Already installed'
printf 'Unexpected data\n' > "$sandbox/tampered"
export AC_POWER_RETURN_TEST_PAYLOAD="$sandbox/tampered"
if bash "$root/docs/install.sh"; then
    printf '%s\n' 'The installer accepted a modified payload.' >&2
    exit 1
fi
cmp "$script" "$AC_POWER_RETURN_BIN_DIR/ac-power-return"
! compgen -G "$AC_POWER_RETURN_BIN_DIR/.ac-power-return.*"
