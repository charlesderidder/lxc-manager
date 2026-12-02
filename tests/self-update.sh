#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -f -- "$test_dir/update" "$test_dir/lxc-manager" "$test_dir/legacy" "$test_dir/download" "$test_dir/log"; rmdir -- "$test_dir"' EXIT

INSTALL_PATH="$test_dir/lxc-manager"
UPDATE_PATH="$test_dir/update"
SCRIPT_URL="https://example.invalid/lxc-manager.sh"
export test_dir

source <(sed -n '/^update_link_is_managed() {/,/^self_update() {/p' "$repo_dir/lxc-manager.sh" | sed '$d')
source <(sed -n '/^self_update() {/,/^}$/p' "$repo_dir/lxc-manager.sh")

title() { :; }
info() { :; }
ok() { :; }
warn() { printf 'WARN: %s\n' "$*"; }
error_msg() { printf 'ERROR: %s\n' "$*"; }
log() { :; }
command_exists() { return 0; }
curl() { cat "$test_dir/download"; }
sudo() { "$@"; }
export -f curl sudo

write_legacy() {
    printf '%s\n' '#!/usr/bin/env bash' \
        '# Charles de Ridder - Proxmox LXC Manager' \
        'readonly INSTALL_PATH="/usr/local/bin/charlesderidder"' > "$1"
}

printf '#!/usr/bin/env bash\necho old\n' > "$INSTALL_PATH"
ensure_update_link
[[ -L "$UPDATE_PATH" && "$(readlink "$UPDATE_PATH")" == "$INSTALL_PATH" ]]
ensure_update_link

rm -- "$UPDATE_PATH"
write_legacy "$UPDATE_PATH"
ensure_update_link
[[ -L "$UPDATE_PATH" && "$(readlink "$UPDATE_PATH")" == "$INSTALL_PATH" ]]

rm -- "$UPDATE_PATH"
write_legacy "$test_dir/legacy"
ln -s "$test_dir/legacy" "$UPDATE_PATH"
ensure_update_link
[[ -L "$UPDATE_PATH" && "$(readlink "$UPDATE_PATH")" == "$INSTALL_PATH" ]]
[[ -f "$test_dir/legacy" ]]

rm -- "$UPDATE_PATH"
printf 'unrelated command\n' > "$UPDATE_PATH"
if ensure_update_link; then
    echo "Onbekende update-opdracht is ten onrechte geaccepteerd." >&2
    exit 1
fi
[[ "$(cat "$UPDATE_PATH")" == 'unrelated command' ]]

printf '#!/usr/bin/env bash\necho new-version\n' > "$test_dir/download"
output=$(self_update)
[[ "$output" == 'new-version' ]]
[[ "$("$INSTALL_PATH")" == 'new-version' ]]

printf 'not a script\n' > "$test_dir/download"
if self_update; then
    echo "Ongeldige download is ten onrechte geaccepteerd." >&2
    exit 1
fi
[[ "$("$INSTALL_PATH")" == 'new-version' ]]

run_installer() (
    source <(
        sed \
            -e "s|^readonly INSTALL_PATH=.*|readonly INSTALL_PATH=\"$INSTALL_PATH\"|" \
            -e "s|^readonly UPDATE_PATH=.*|readonly UPDATE_PATH=\"$UPDATE_PATH\"|" \
            "$repo_dir/install.sh"
    )
)

printf '#!/usr/bin/env bash\necho installer-version\n' > "$test_dir/download"
if run_installer; then
    echo "Installatie heeft een onbekende opdracht geaccepteerd." >&2
    exit 1
fi
[[ "$(cat "$UPDATE_PATH")" == 'unrelated command' ]]
[[ "$("$INSTALL_PATH")" == 'new-version' ]]

write_legacy "$UPDATE_PATH"
run_installer
[[ -L "$UPDATE_PATH" && "$(readlink "$UPDATE_PATH")" == "$INSTALL_PATH" ]]
[[ "$("$UPDATE_PATH")" == 'installer-version' ]]

rm -- "$UPDATE_PATH"
write_legacy "$UPDATE_PATH"
sed \
    -e "s|^readonly INSTALL_PATH=.*|readonly INSTALL_PATH=\"$INSTALL_PATH\"|" \
    -e "s|^readonly UPDATE_PATH=.*|readonly UPDATE_PATH=\"$UPDATE_PATH\"|" \
    -e "s|^readonly LOG_FILE=.*|readonly LOG_FILE=\"$test_dir/log\"|" \
    -e 's|^readonly PCT_BIN=.*|readonly PCT_BIN="/bin/true"|' \
    -e 's|^if (( EUID != 0 )); then|if false; then|' \
    "$repo_dir/lxc-manager.sh" > "$test_dir/download"
if output=$(self_update </dev/null); then
    echo "Niet-interactieve start had moeten stoppen." >&2
    exit 1
fi
[[ "$output" == *'Update-opdracht verwijst nu naar'* ]]
[[ -L "$UPDATE_PATH" && "$(readlink "$UPDATE_PATH")" == "$INSTALL_PATH" ]]
rm -f -- "$test_dir/log"

echo "Zelfupdate en migratie: tests geslaagd."
