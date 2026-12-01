#!/usr/bin/env bash
set -euo pipefail

install_ac_power_return() {
    local url='https://raw.githubusercontent.com/TheSatchel/ac-power-return/4bc7ba68f8403519d85b23c7e0b4003ab9464c0b/linux/ac-power-return.sh'
    local expected='4b225b0b6cc8b8c7d88ac12ed624a1d1868715f00c59d8c894bf69d291b1d219'
    local bin_dir="${AC_POWER_RETURN_BIN_DIR:-$HOME/.local/bin}"
    local destination="$bin_dir/ac-power-return"
    local actual

    mkdir -p -- "$bin_dir"
    staging=$(mktemp "$bin_dir/.ac-power-return.XXXXXXXX")
    trap 'rm -- "$staging"' EXIT
    curl --proto '=https' -fsSL --retry 2 -o "$staging" "$url" || return 1
    actual=$(sha256sum < "$staging")
    if [[ "${actual%% *}" != "$expected" ]]; then
        printf '%s\n' 'Linux helper SHA-256 mismatch.' >&2
        return 1
    fi

    if [[ -e "$destination" || -L "$destination" ]]; then
        if [[ -f "$destination" && ! -L "$destination" && -x "$destination" ]] && cmp -s -- "$destination" "$staging"; then
            printf 'Already installed at %s\n' "$destination"
            return 0
        fi
        printf 'An existing file was kept at %s\n' "$destination" >&2
        return 1
    fi

    chmod 755 -- "$staging"
    ln -T -- "$staging" "$destination"
    printf 'Installed at %s\n' "$destination"
    printf 'Check compatibility with: %q probe\n' "$destination"
}

install_ac_power_return
