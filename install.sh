#!/usr/bin/env bash

set -Eeuo pipefail

readonly SCRIPT_URL="https://raw.githubusercontent.com/charlesderidder/lxc-manager/master/lxc-manager.sh"
readonly INSTALL_PATH="/usr/local/bin/lxc-manager"

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

if ! command -v curl >/dev/null 2>&1; then
    if (( EUID == 0)); then
        apt-get update
        apt-get install -y curl
    else
        sudo apt-get update
        sudo apt-get install -y curl
    fi
fi

temp_file=$(mktemp)
trap 'rm -f "$temp_file"' EXIT

printf '[INFO] LXC Manager downloaden...\n'

if ! curl -fsSL "$SCRIPT_URL" | sed 's/\r$//' > "$temp_file"; then
    printf '[FOUT] Download mislukt.\n' >&2
    exit 1
fi

if [[ ! -s "$temp_file" ]]; then
    printf '[FOUT] Het gedownloadde bestand is leeg.\n' >&2
    exit 1
fi

IFS= read -r first_line < "$temp_file"
if [[ "$first_line" != '#!'*bash* ]] || ! bash -n "$temp_file"; then
    printf '[FOUT] Het gedownloadde bestand is geen geldig Bash-script.\n' >&2
    exit 1
fi

if (( EUID == 0)); then
    install_command=(install -m 0755 "$temp_file" "$INSTALL_PATH")
else
    install_command=(sudo install -m 0755 "$temp_file" "$INSTALL_PATH")
fi

if ! "${install_command[@]}"; then
    printf '[FOUT] Het script kon niet naar %s worden geïnstalleerd.\n' "$INSTALL_PATH" >&2
    exit 1
fi

printf '[ OK ] Geïnstalleerd als %s\n' "$INSTALL_PATH"

if (( EUID == 0)); then
    exec "$INSTALL_PATH"
else
    exec sudo -E "$INSTALL_PATH"
fi
