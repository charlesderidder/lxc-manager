#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -f -- "$test_dir/config" "$test_dir/credentials" "$test_dir/restarted"; rmdir -- "$test_dir"' EXIT

source <(
    sed -n '/^show_cronmaster_credentials() {/,/^menu_application_support() {/p' "$repo_dir/lxc-manager.sh" |
        sed '$d; s|/opt/cronmaster/\.env|'"$test_dir"'/config|g; s|/root/cronmaster\.creds|'"$test_dir"'/credentials|g'
)
source <(sed -n '/^menu_application_support() {/,/^}$/p; /^main_menu() {/,/^}$/p' "$repo_dir/lxc-manager.sh")

title() { :; }
ok() { printf 'OK: %s\n' "$*"; }
error_msg() { printf 'ERROR: %s\n' "$*"; }
header() { :; }
pause() { :; }
clear() { :; }
systemctl() {
    [[ "$1" == restart && "$2" == cronmaster.service ]]
    printf 'restarted\n' > "$test_dir/restarted"
    return "${restart_failure:-0}"
}

printf 'NODE_ENV=production\nAUTH_PASSWORD=old\nPORT=3000\n' > "$test_dir/config"
printf 'CronMaster Credentials\nPassword: old\n\nWeb UI: http://example:3000\n' > "$test_dir/credentials"

password=' spaces "quotes" \slashes $dollar '
printf '%s\n%s\n' "$password" "$password" | change_cronmaster_password
grep -Fx 'AUTH_PASSWORD=" spaces \"quotes\" \\slashes $dollar "' "$test_dir/config"
grep -Fx 'PORT=3000' "$test_dir/config"
grep -Fx "Password: $password" "$test_dir/credentials"
grep -Fx 'Web UI: http://example:3000' "$test_dir/credentials"
test -f "$test_dir/restarted"
show_cronmaster_credentials | grep -Fx "Password: $password"

rm -f -- "$test_dir/restarted"
if printf 'first\nsecond\n' | change_cronmaster_password; then
    echo "Verschillende wachtwoorden zijn ten onrechte geaccepteerd." >&2
    exit 1
fi
grep -Fx "Password: $password" "$test_dir/credentials"
test ! -e "$test_dir/restarted"

printf 'AUTH_PASSWORD=one\nAUTH_PASSWORD=two\n' > "$test_dir/config"
if change_cronmaster_password </dev/null; then
    echo "Dubbele wachtwoordinstellingen zijn ten onrechte geaccepteerd." >&2
    exit 1
fi

printf 'AUTH_PASSWORD=old\n' > "$test_dir/config"
rm -f -- "$test_dir/credentials"
restart_failure=1
if printf 'new\nnew\n' | change_cronmaster_password; then
    echo "Mislukte herstart is niet gemeld." >&2
    exit 1
fi
grep -Fx 'AUTH_PASSWORD="new"' "$test_dir/config"
grep -Fx 'Password: new' "$test_dir/credentials"

restart_failure=0
mv() {
    if [[ "${*: -1}" == "$test_dir/credentials" ]]; then
        return 1
    fi
    command mv "$@"
}
if printf 'another\nanother\n' | change_cronmaster_password; then
    echo "Mislukt opslaan is niet gemeld." >&2
    exit 1
fi
grep -Fx 'AUTH_PASSWORD="new"' "$test_dir/config"
grep -Fx 'Password: new' "$test_dir/credentials"

menu_output=$(printf '7\n1\n1\n0\n0\nq\n' | (main_menu))
[[ "$menu_output" == *'7) Applicaties ondersteuning'* ]]
[[ "$menu_output" == *'Password: new'* ]]

echo "CronMaster ondersteuning: tests geslaagd."
