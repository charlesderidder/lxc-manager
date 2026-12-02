#!/usr/bin/env bash

set -Eeuo pipefail

readonly SCRIPT_URL="https://raw.githubusercontent.com/charlesderidder/lxc-manager/master/lxc-manager.sh"
readonly INSTALL_PATH="/usr/local/bin/lxc-manager"
readonly UPDATE_PATH="/usr/local/bin/update"

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

update_link_is_managed() {
    [[ -f "$UPDATE_PATH" ]] &&
        grep -Fxq '# Charles de Ridder - Proxmox LXC Manager' "$UPDATE_PATH" &&
        grep -Eq '^readonly INSTALL_PATH="/usr/local/bin/(charlesderidder|lxc-manager)"$' "$UPDATE_PATH"
}

if [[ -e "$UPDATE_PATH" || -L "$UPDATE_PATH" ]] &&
   { [[ ! -L "$UPDATE_PATH" ]] || [[ "$(readlink "$UPDATE_PATH")" != "$INSTALL_PATH" ]]; } &&
   ! update_link_is_managed; then
    printf '[FOUT] %s bestaat al en is geen herkenbare LXC Manager-installatie; niets overschreven.\n' "$UPDATE_PATH" >&2
    exit 1
fi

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
    privileged=()
else
    privileged=(sudo)
fi

if ! "${privileged[@]}" install -m 0755 "$temp_file" "$INSTALL_PATH"; then
    printf '[FOUT] Het script kon niet naar %s worden geïnstalleerd.\n' "$INSTALL_PATH" >&2
    exit 1
fi

if [[ -L "$UPDATE_PATH" ]]; then
    if [[ "$(readlink "$UPDATE_PATH")" != "$INSTALL_PATH" ]]; then
        if ! update_link_is_managed || ! "${privileged[@]}" ln -sfnT "$INSTALL_PATH" "$UPDATE_PATH"; then
            printf '[FOUT] Snelkoppeling %s kon niet veilig worden bijgewerkt.\n' "$UPDATE_PATH" >&2
            exit 1
        fi
    fi
elif [[ -e "$UPDATE_PATH" ]]; then
    if ! update_link_is_managed || ! "${privileged[@]}" ln -sfnT "$INSTALL_PATH" "$UPDATE_PATH"; then
        printf '[FOUT] Oude opdracht %s kon niet veilig worden bijgewerkt.\n' "$UPDATE_PATH" >&2
        exit 1
    fi
elif ! "${privileged[@]}" ln -sT "$INSTALL_PATH" "$UPDATE_PATH"; then
    printf '[FOUT] Snelkoppeling %s kon niet worden aangemaakt.\n' "$UPDATE_PATH" >&2
    exit 1
fi

printf '[ OK ] Geïnstalleerd als %s\n' "$INSTALL_PATH"
printf '[INFO] Start het menu met: update of lxc-manager\n'
