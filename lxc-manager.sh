#!/usr/bin/env bash
# ==============================================================================
# Charles de Ridder - Proxmox LXC Manager
# Version 4.0 FAST
# ==============================================================================

set -uo pipefail

# ==============================================================================
# CONFIGURATION
# ==============================================================================

readonly VERSION="4.0"

readonly INSTALL_PATH="/usr/local/bin/lxc-manager"
readonly UPDATE_PATH="/usr/local/bin/update"

readonly SCRIPT_URL="https://raw.githubusercontent.com/charlesderidder/lxc-manager/master/lxc-manager.sh"

readonly LOG_FILE="/var/log/lxc-manager.log"
readonly PROXMOXLIB="/usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js"

readonly PCT_BIN="/usr/sbin/pct"

# ==============================================================================
# ROOT
# ==============================================================================

if (( EUID != 0 )); then
    exec sudo -E "$0" "$@"
fi

# ==============================================================================
# ENVIRONMENT
# ==============================================================================

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

if [[ ! -x "$PCT_BIN" ]]; then
    echo "FOUT: Proxmox pct niet gevonden: $PCT_BIN"
    exit 1
fi

# ==============================================================================
# COLORS
# ==============================================================================

if [[ -t 1 ]]; then
    readonly RED=$'\033[0;31m'
    readonly GREEN=$'\033[0;32m'
    readonly YELLOW=$'\033[1;33m'
    readonly BLUE=$'\033[0;34m'
    readonly MAGENTA=$'\033[0;35m'
    readonly CYAN=$'\033[0;36m'
    readonly WHITE=$'\033[0;37m'
    readonly BOLD=$'\033[1m'
    readonly DIM=$'\033[2m'
    readonly NC=$'\033[0m'
else
    readonly RED=""
    readonly GREEN=""
    readonly YELLOW=""
    readonly BLUE=""
    readonly MAGENTA=""
    readonly CYAN=""
    readonly WHITE=""
    readonly BOLD=""
    readonly DIM=""
    readonly NC=""
fi

# ==============================================================================
# GLOBAL CACHE
# ==============================================================================

declare -a CT_LIST=()
declare -A CT_NAME=()
declare -A CT_STATUS=()

CT_CACHE_LOADED=0

# ==============================================================================
# BASIC FUNCTIONS
# ==============================================================================

ts() {
    date '+%Y-%m-%d %H:%M:%S'
}

log() {
    printf '[%s] %s\n' "$(ts)" "$*" >> "$LOG_FILE"
}

info() {
    printf '%b[INFO]%b %s\n' "$CYAN" "$NC" "$*"
}

ok() {
    printf '%b[ OK ]%b %s\n' "$GREEN" "$NC" "$*"
}

warn() {
    printf '%b[WARN]%b %s\n' "$YELLOW" "$NC" "$*"
}

error_msg() {
    printf '%b[ERROR]%b %s\n' "$RED" "$NC" "$*"
}

pause() {
    printf '\n'
    read -r -p "Druk op Enter om verder te gaan..."
}

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# ==============================================================================
# SCREEN / HEADER
# ==============================================================================

header() {
    clear

    printf '%b' "$CYAN"

    cat <<'EOF'
╔══════════════════════════════════════════════════════════════════════════════╗
║                                                                              ║
║   ██████╗ ██████╗  ██████╗ ██╗  ██╗███╗   ███╗ ██████╗ ██╗  ██╗              ║
║   ██╔══██╗██╔══██╗██╔═══██╗╚██╗██╔╝████╗ ████║██╔═══██╗╚██╗██╔╝              ║
║   ██████╔╝██████╔╝██║   ██║ ╚███╔╝ ██╔████╔██║██║   ██║ ╚███╔╝               ║
║   ██╔═══╝ ██╔══██╗██║   ██║ ██╔██╗ ██║╚██╔╝██║██║   ██║ ██╔██╗               ║
║   ██║     ██║  ██║╚██████╔╝██╔╝ ██╗██║ ╚═╝ ██║╚██████╔╝██╔╝ ██╗              ║
║   ╚═╝     ╚═╝  ╚═╝ ╚═════╝ ╚═╝  ╚═╝╚═╝     ╚═╝ ╚═════╝ ╚═╝  ╚═╝              ║
║                                                                              ║
╠══════════════════════════════════════════════════════════════════════════════╣
EOF

    printf "║   %-75s║\n" "Proxmox LXC Manager"
    printf "║   %-75s║\n" "Beheer, onderhoud en installaties voor Proxmox"
    printf "║   %-75s║\n" "Versie: $VERSION"

    cat <<'EOF'
╚══════════════════════════════════════════════════════════════════════════════╝
EOF

    printf '%b' "$NC"
}

title() {
    printf '\n%b%s%b\n' "$CYAN" "$1" "$NC"
    printf '%s\n' "──────────────────────────────────────────────────────────────────────────────"
}

section() {
    printf '\n%b── %s ──%b\n' "$CYAN" "$1" "$NC"
}

# ==============================================================================
# CONTAINER CACHE
# ==============================================================================

load_container_cache() {

    (( CT_CACHE_LOADED == 1 )) && return 0

    CT_LIST=()
    CT_NAME=()
    CT_STATUS=()

    while read -r id name status; do

        [[ "$id" =~ ^[0-9]+$ ]] || continue

        CT_LIST+=("$id")
        CT_NAME["$id"]="${name:-onbekend}"
        CT_STATUS["$id"]="${status:-unknown}"

    done < <(
        "$PCT_BIN" list 2>/dev/null |
        awk '
            NR > 1 {
                id=$1
                status=$2
                name=$3
                for (i=4; i<=NF; i++) name=name " " $i
                print id, name, status
            }
        '
    )

    CT_CACHE_LOADED=1
}

invalidate_container_cache() {
    CT_CACHE_LOADED=0
    CT_LIST=()
    CT_NAME=()
    CT_STATUS=()
}

list_cts() {
    load_container_cache

    local ct
    for ct in "${CT_LIST[@]}"; do
        printf '%s\n' "$ct"
    done
}

ct_exists() {
    local ct="$1"

    load_container_cache

    [[ -n "${CT_NAME[$ct]+x}" ]]
}

ct_running() {
    local ct="$1"

    load_container_cache

    [[ "${CT_STATUS[$ct]:-}" == "running" ]]
}

get_ct_name() {
    local ct="$1"

    load_container_cache

    printf '%s\n' "${CT_NAME[$ct]:-onbekend}"
}

guest_exists() {
    local vmid="$1"

    if "$PCT_BIN" status "$vmid" >/dev/null 2>&1; then
        return 0
    fi

    if command_exists qm && qm status "$vmid" >/dev/null 2>&1; then
        return 0
    fi

    return 1
}

guest_type_label() {
    local vmid="$1"

    if "$PCT_BIN" status "$vmid" >/dev/null 2>&1; then
        echo "LXC"
    elif command_exists qm && qm status "$vmid" >/dev/null 2>&1; then
        echo "VM"
    else
        echo "onbekend"
    fi
}

# ==============================================================================
# MAIN DASHBOARD
# ==============================================================================

show_dashboard() {

    local host_uptime
    local host_load
    local memory
    local disk

    host_uptime=$(uptime -p 2>/dev/null || echo "onbekend")
    host_load=$(awk '{print $1, $2, $3}' /proc/loadavg 2>/dev/null || echo "onbekend")
    memory=$(free -h 2>/dev/null | awk '/^Mem:/ {print $3 "/" $2}' || echo "onbekend")
    disk=$(df -h / 2>/dev/null | awk 'NR==2 {print $3 "/" $2 " (" $5 ")"}' || echo "onbekend")

    printf '\n%bHost%b\n' "$BOLD" "$NC"
    printf '  Uptime : %s\n' "$host_uptime"
    printf '  Load   : %s\n' "$host_load"
    printf '  Memory : %s\n' "$memory"
    printf '  Disk   : %s\n' "$disk"
}

# ==============================================================================
# TIMEZONE
# ==============================================================================

check_timezone() {

    local current_tz answer

    title "Tijdzone controleren"

    if ! command_exists timedatectl; then
        warn "timedatectl niet gevonden."
        return
    fi

    current_tz=$(timedatectl show --property=Timezone --value 2>/dev/null || echo "onbekend")

    if [[ "$current_tz" == "Europe/Amsterdam" ]]; then
        ok "Tijdzone is correct: $current_tz"
        return
    fi

    warn "Huidige tijdzone: $current_tz"

    read -r -p "Overschakelen naar Europe/Amsterdam? [Y/n]: " answer

    if [[ -z "$answer" || "$answer" =~ ^[Yy]$ ]]; then

        if timedatectl set-timezone Europe/Amsterdam; then

            if command_exists locale-gen; then
                locale-gen nl_NL.UTF-8 >/dev/null 2>&1 || true
            fi

            if command_exists update-locale; then
                update-locale LANG=nl_NL.UTF-8 >/dev/null 2>&1 || true
            fi

            log "TIMEZONE: Europe/Amsterdam"
            ok "Tijdzone ingesteld op Europe/Amsterdam."

        else
            error_msg "Tijdzone kon niet worden ingesteld."
        fi

    else
        info "Tijdzone ongewijzigd."
    fi
}

# ==============================================================================
# DISK RESIZE
# ==============================================================================

resize_ct_disk() {

    local ct size

    title "Schijfruimte toevoegen aan container"

    read -r -p "CTID: " ct

    if ! ct_exists "$ct"; then
        error_msg "Container $ct bestaat niet."
        return
    fi

    read -r -p "Extra ruimte (bijv. 5G, 10G, 500M): " size

    if [[ ! "$size" =~ ^[0-9]+[GM]$ ]]; then
        error_msg "Ongeldig formaat. Gebruik bijvoorbeeld 5G of 500M."
        return
    fi

    log "RESIZE START: CT=$ct SIZE=$size"

    if "$PCT_BIN" resize "$ct" rootfs "$size"; then
        ok "$size toegevoegd aan CT $ct."
        log "RESIZE SUCCESS: CT=$ct SIZE=$size"
    else
        error_msg "Schijfruimte kon niet worden vergroot."
        log "RESIZE FAIL: CT=$ct SIZE=$size"
    fi
}

# ==============================================================================
# DISK USAGE
# ==============================================================================

check_ct_disk_usage() {

    local ct name df_output total used avail usep usep_num

    title "LXC schijfruimte overzicht"

    load_container_cache

    if (( ${#CT_LIST[@]} == 0 )); then
        warn "Geen LXC containers gevonden."
        return
    fi

    printf '%-7s %-24s %-12s %-12s %-12s %-8s\n' \
        "CTID" "Naam" "Totaal" "Gebruikt" "Vrij" "Gebruik"

    printf '%-7s %-24s %-12s %-12s %-12s %-8s\n' \
        "-------" "------------------------" "------------" "------------" "------------" "--------"

    for ct in "${CT_LIST[@]}"; do

        name="${CT_NAME[$ct]:-onbekend}"

        if [[ "${CT_STATUS[$ct]:-}" == "running" ]]; then

            df_output=$(
                "$PCT_BIN" exec "$ct" -- df -h / 2>/dev/null |
                awk 'NR==2 {print $2, $3, $4, $5}'
            )

            if [[ -n "$df_output" ]]; then

                read -r total used avail usep <<< "$df_output"

                usep_num="${usep%%%}"

                if [[ "$usep_num" =~ ^[0-9]+$ ]] && (( usep_num >= 75 )); then
                    printf '%b%-7s %-24.24s %-12s %-12s %-12s %-8s%b\n' \
                        "$RED" "$ct" "$name" "$total" "$used" "$avail" "$usep" "$NC"
                else
                    printf '%-7s %-24.24s %-12s %-12s %-12s %-8s\n' \
                        "$ct" "$name" "$total" "$used" "$avail" "$usep"
                fi

            else

                printf '%-7s %-24.24s %-12s %-12s %-12s %-8s\n' \
                    "$ct" "$name" "?" "?" "?" "fout"

            fi

        else

            printf '%-7s %-24.24s %-12s %-12s %-12s %-8s\n' \
                "$ct" "$name" "-" "-" "-" "gestopt"

        fi

    done

    printf '\n%bRood = 75%% of meer gebruikt.%b\n' "$DIM" "$NC"
}

# ==============================================================================
# BACKUP STORAGE
# ==============================================================================

show_backup_storage_overview() {

    title "Backup storage overzicht"

    if ! command_exists pvesm; then
        warn "pvesm niet gevonden."
        return
    fi

    pvesm status 2>/dev/null || warn "Kon storage status niet ophalen."
}

# ==============================================================================
# BACKUP JOBS
# ==============================================================================

show_backup_jobs_overview() {

    local jobs_file="/etc/pve/jobs.cfg"

    title "Geconfigureerde backupjobs"

    if [[ ! -f "$jobs_file" ]]; then
        warn "Geen jobs.cfg gevonden."
        return
    fi

    awk '
        /^vzdump:/ {
            if (job != "") {
                printf "Job       : %s\n", job
                printf "Schema    : %s\n", schedule
                printf "Storage   : %s\n", storage
                printf "Node      : %s\n", node
                printf "Modus     : %s\n", mode
                printf "Selectie  : %s\n\n", selection
            }

            job=$2
            gsub(/^[ \t]+|[ \t]+$/, "", job)

            schedule="-"
            storage="-"
            node="alle"
            mode="snapshot"
            selection="all"

            next
        }

        /^[ \t]+schedule / {
            schedule=$0
            sub(/^[ \t]+schedule /, "", schedule)
            next
        }

        /^[ \t]+storage / {
            storage=$0
            sub(/^[ \t]+storage /, "", storage)
            next
        }

        /^[ \t]+node / {
            node=$0
            sub(/^[ \t]+node /, "", node)
            next
        }

        /^[ \t]+mode / {
            mode=$0
            sub(/^[ \t]+mode /, "", mode)
            next
        }

        /^[ \t]+vmid / {
            selection=$0
            sub(/^[ \t]+vmid /, "VMIDs: ", selection)
            next
        }

        /^[ \t]+all 1/ {
            selection="all"
            next
        }

        END {
            if (job != "") {
                printf "Job       : %s\n", job
                printf "Schema    : %s\n", schedule
                printf "Storage   : %s\n", storage
                printf "Node      : %s\n", node
                printf "Modus     : %s\n", mode
                printf "Selectie  : %s\n", selection
            }
        }
    ' "$jobs_file"
}

# ==============================================================================
# RECENT BACKUP TASKS
# ==============================================================================

show_recent_backup_tasks() {

    title "Recente backup taken"

    if ! command_exists pvenode; then
        warn "pvenode niet gevonden."
        return
    fi

    pvenode task list \
        --sourceall \
        --typefilter vzdump \
        --limit 10 2>/dev/null ||
        warn "Kon recente backup taken niet ophalen."
}

# ==============================================================================
# MANUAL BACKUP
# ==============================================================================

start_manual_backup() {

    local vmid storage mode guest_type confirm
    local -a cmd

    title "Handmatige backup"

    if ! command_exists vzdump; then
        warn "vzdump niet gevonden."
        return
    fi

    read -r -p "VMID/CTID: " vmid

    if [[ ! "$vmid" =~ ^[0-9]+$ ]]; then
        warn "Ongeldig ID."
        return
    fi

    if ! guest_exists "$vmid"; then
        warn "Guest $vmid bestaat niet."
        return
    fi

    guest_type=$(guest_type_label "$vmid")

    echo
    echo "Backupmodus:"
    echo "  1) snapshot (aanbevolen)"
    echo "  2) suspend"
    echo "  3) stop"

    read -r -p "Keuze [1-3]: " mode

    case "${mode:-1}" in
        1) mode="snapshot" ;;
        2) mode="suspend" ;;
        3) mode="stop" ;;
        *)
            warn "Ongeldige modus."
            return
            ;;
    esac

    read -r -p "Storage ID (leeg = standaard): " storage

    echo
    info "Type    : $guest_type"
    info "ID      : $vmid"
    info "Modus   : $mode"
    info "Storage : ${storage:-standaard}"

    echo

    read -r -p "Backup starten? [ja/nee]: " confirm

    [[ "$confirm" != "ja" ]] && {
        info "Geannuleerd."
        return
    }

    cmd=(vzdump "$vmid" --mode "$mode")

    [[ -n "$storage" ]] && cmd+=(--storage "$storage")

    log "MANUAL BACKUP START: guest=$vmid type=$guest_type mode=$mode storage=${storage:-default}"

    if "${cmd[@]}"; then
        ok "Backup succesvol uitgevoerd."
        log "MANUAL BACKUP SUCCESS: guest=$vmid"
    else
        error_msg "Backup mislukt."
        log "MANUAL BACKUP FAIL: guest=$vmid"
    fi
}

# ==============================================================================
# BACKUP MENU
# ==============================================================================

menu_backups() {

    while true; do

        header

        echo "BACKUP & DIAGNOSE"
        echo

        echo " 1) Backup storage overzicht"
        echo " 2) Geconfigureerde backupjobs"
        echo " 3) Recente backup taken"
        echo " 4) Handmatige backup starten"
        echo
        echo " 0) Terug"
        echo

        read -r -p "Keuze: " choice

        case "$choice" in
            1)
                show_backup_storage_overview
                pause
                ;;
            2)
                show_backup_jobs_overview
                pause
                ;;
            3)
                show_recent_backup_tasks
                pause
                ;;
            4)
                start_manual_backup
                pause
                ;;
            0)
                return
                ;;
            *)
                warn "Ongeldige keuze."
                sleep 0.5
                ;;
        esac
    done
}

# ==============================================================================
# CONTAINER UPDATE
# ==============================================================================

update_container() {

    local ct="$1"

    if ! ct_exists "$ct"; then
        warn "Container $ct bestaat niet."
        return 1
    fi

    if ! ct_running "$ct"; then
        log "SKIP UPDATE CT $ct (gestopt)"
        info "CT $ct is gestopt — overgeslagen."
        return 0
    fi

    log "UPDATE CT $ct"

    if "$PCT_BIN" exec "$ct" -- \
        apt-get update &&
       "$PCT_BIN" exec "$ct" -- \
        env DEBIAN_FRONTEND=noninteractive apt-get -y dist-upgrade &&
       "$PCT_BIN" exec "$ct" -- \
        apt-get -y autoremove &&
       "$PCT_BIN" exec "$ct" -- \
        apt-get -y autoclean; then

        ok "CT $ct bijgewerkt."
        log "UPDATE SUCCESS CT $ct"

    else

        warn "Update van CT $ct mislukt."
        log "UPDATE FAIL CT $ct"
        return 1
    fi
}

update_all_cts() {

    local ct

    title "Alle containers bijwerken"

    load_container_cache

    if (( ${#CT_LIST[@]} == 0 )); then
        warn "Geen containers gevonden."
        return
    fi

    for ct in "${CT_LIST[@]}"; do
        update_container "$ct"
    done
}

update_single_ct() {

    local ct="$1"

    update_container "$ct"
}

# ==============================================================================
# FULL SYSTEM UPDATE
# ==============================================================================

update_full_system() {

    local ct failed=0

    title "Volledige systeemupdate (host + draaiende containers)"

    section "Proxmox host"

    if ! apt-get update ||
       ! DEBIAN_FRONTEND=noninteractive apt-get dist-upgrade -y; then
        error_msg "Host update mislukt; containers worden niet bijgewerkt."
        log "FULL UPDATE HOST FAIL"
        return 1
    fi

    ok "Host bijgewerkt."
    log "FULL UPDATE HOST SUCCESS"

    while read -r ct; do

        [[ -z "$ct" ]] && continue

        section "Container $ct"

        if "$PCT_BIN" exec "$ct" -- bash -c \
            'apt-get update && DEBIAN_FRONTEND=noninteractive apt-get upgrade -y' </dev/null; then
            ok "CT $ct bijgewerkt."
            log "FULL UPDATE SUCCESS CT $ct"
        else
            warn "Update van CT $ct mislukt."
            log "FULL UPDATE FAIL CT $ct"
            failed=1
        fi

    done < <("$PCT_BIN" list 2>/dev/null | awk '$2=="running" {print $1}')

    echo

    if (( failed )); then
        warn "Volledige systeemupdate voltooid met fouten."
        return 1
    fi

    ok "Volledige systeemupdate voltooid."

    if [[ -f /var/run/reboot-required ]]; then
        warn "Herstart van de host vereist."
    fi
}

# ==============================================================================
# CONTAINER CLEANUP
# ==============================================================================

cleanup_container() {

    local ct="$1"

    if ! ct_exists "$ct"; then
        warn "Container $ct bestaat niet."
        return
    fi

    if ! ct_running "$ct"; then
        info "CT $ct is gestopt — overgeslagen."
        return
    fi

    log "CLEANUP CT $ct"

    if "$PCT_BIN" exec "$ct" -- apt-get -y autoremove &&
       "$PCT_BIN" exec "$ct" -- apt-get -y autoclean &&
       "$PCT_BIN" exec "$ct" -- apt-get -y clean; then

        ok "CT $ct opgeschoond."
        log "CLEANUP SUCCESS CT $ct"

    else

        warn "Cleanup van CT $ct mislukt."
        log "CLEANUP FAIL CT $ct"
    fi
}

cleanup_all_cts() {

    local ct

    title "Alle containers opschonen"

    load_container_cache

    for ct in "${CT_LIST[@]}"; do
        cleanup_container "$ct"
    done
}

cleanup_single_ct() {

    local ct="$1"

    cleanup_container "$ct"
}

# ==============================================================================
# PROXMOX HOST UPDATE
# ==============================================================================

update_proxmox_host() {

    title "Proxmox host systeem updaten"

    section "APT update"

    if apt-get update -y; then
        ok "Repositories bijgewerkt."
    else
        warn "apt update had problemen."
    fi

    section "Dist upgrade"

    if DEBIAN_FRONTEND=noninteractive apt-get dist-upgrade -y \
        -o Dpkg::Options::="--force-confdef" \
        -o Dpkg::Options::="--force-confold"; then

        ok "Pakketten bijgewerkt."

    else
        warn "dist-upgrade had problemen."
    fi

    section "Autoremove"

    if apt-get autoremove -y; then
        ok "Onnodige pakketten verwijderd."
    fi

    section "Autoclean"

    if apt-get autoclean -y; then
        ok "APT cache opgeschoond."
    fi

    log "HOST UPDATE voltooid"

    echo
    ok "Proxmox host update voltooid."

    echo
    section "Subscription melding"

    echo "Na een Proxmox update kan de subscription-popup terugkomen."

    read -r -p "Melding nu verwijderen? [Y/n]: " answer

    if [[ -z "$answer" || "$answer" =~ ^[Yy]$ ]]; then
        remove_subscription_notice
    fi

    echo

    if [[ -f /var/run/reboot-required ]]; then
        warn "Herstart vereist."
    else
        ok "Geen herstart vereist."
    fi
}

# ==============================================================================
# SUBSCRIPTION PATCH
# ==============================================================================

subscription_patch_present() {

    [[ -f "$PROXMOXLIB" ]] || return 1

    grep -qE 'orig_cmd\(\);[[:space:]]*return;' "$PROXMOXLIB" 2>/dev/null
}

remove_subscription_notice() {

    title "Proxmox subscription melding verwijderen"

    if [[ ! -f "$PROXMOXLIB" ]]; then
        warn "Bestand niet gevonden:"
        echo "  $PROXMOXLIB"
        return
    fi

    if [[ ! -f "${PROXMOXLIB}.bak" ]]; then

        cp "$PROXMOXLIB" "${PROXMOXLIB}.bak"

        ok "Backup aangemaakt."

    else

        info "Backup bestaat al:"
        echo "  ${PROXMOXLIB}.bak"

        read -r -p "Backup overschrijven? [Y/n]: " backup_choice

        if [[ -z "$backup_choice" || "$backup_choice" =~ ^[Yy]$ ]]; then
            cp "$PROXMOXLIB" "${PROXMOXLIB}.bak"
            ok "Backup overschreven."
        fi
    fi

    if subscription_patch_present; then
        ok "Subscription melding is al gepatcht."
        return
    fi

    local success=0

    # --------------------------------------------------------------------------
    # Method 1 - Python
    # --------------------------------------------------------------------------

    if command_exists python3; then

        if python3 - "$PROXMOXLIB" <<'PY'
import sys

path = sys.argv[1]

with open(path, "r", encoding="utf-8") as f:
    content = f.read()

old = "function (orig_cmd) {"
new = "function (orig_cmd) {\n\t\torig_cmd();\n\t\treturn;"

if old in content:
    content = content.replace(old, new, 1)

    with open(path, "w", encoding="utf-8") as f:
        f.write(content)
PY
        then
            if subscription_patch_present; then
                success=1
            fi
        fi
    fi

    # --------------------------------------------------------------------------
    # Method 2 - sed fallback
    # --------------------------------------------------------------------------

    if (( success == 0 )); then

        sed -i \
            '0,/function (orig_cmd) {/s//function (orig_cmd) {\n\t\torig_cmd();\n\t\treturn;/' \
            "$PROXMOXLIB" 2>/dev/null || true

        subscription_patch_present && success=1
    fi

    if (( success == 0 )); then
        warn "Patch kon niet worden toegepast."
        log "SUBSCRIPTION PATCH FAILED"
        return
    fi

    systemctl restart pveproxy.service >/dev/null 2>&1 || true

    log "SUBSCRIPTION NOTICE REMOVED"

    ok "Subscription melding verwijderd."

    info "Gebruik Ctrl+F5 of een privévenster in de browser."
}

# ==============================================================================
# RESTORE SUBSCRIPTION
# ==============================================================================

restore_subscription_notice() {

    title "Proxmox subscription melding herstellen"

    if [[ ! -f "$PROXMOXLIB" ]]; then
        warn "Bestand niet gevonden."
        return
    fi

    if [[ -f "${PROXMOXLIB}.bak" ]]; then

        read -r -p "Backup terugplaatsen? [Y/n]: " answer

        if [[ -z "$answer" || "$answer" =~ ^[Yy]$ ]]; then

            cp "${PROXMOXLIB}.bak" "$PROXMOXLIB"
            systemctl restart pveproxy.service >/dev/null 2>&1 || true

            log "SUBSCRIPTION NOTICE RESTORED VIA BACKUP"

            ok "Subscription melding hersteld."

        fi

    else

        warn "Geen backup gevonden."

        read -r -p "Proxmox widget toolkit opnieuw installeren? [Y/n]: " answer

        if [[ -z "$answer" || "$answer" =~ ^[Yy]$ ]]; then

            apt-get install --reinstall proxmox-widget-toolkit -y

            systemctl restart pveproxy.service >/dev/null 2>&1 || true

            log "SUBSCRIPTION NOTICE RESTORED VIA PACKAGE"

            ok "Widget toolkit opnieuw geïnstalleerd."
        fi
    fi

    info "Gebruik Ctrl+F5 om de browsercache te vernieuwen."
}

# ==============================================================================
# REPOSITORY FIX
# ==============================================================================

fix_repositories() {

    title "Proxmox Repository Cleanup & Fix"

    section "Repository bestanden"

    if [[ -d /etc/apt/sources.list.d ]]; then
        find /etc/apt/sources.list.d \
            -maxdepth 1 \
            -type f \
            -printf '%f\n' 2>/dev/null |
            sort
    fi

    section "Enterprise repositories"

    local file

    for file in \
        /etc/apt/sources.list.d/pve-enterprise.list \
        /etc/apt/sources.list.d/ceph.list; do

        if [[ -f "$file" ]]; then

            sed -i 's/^deb /# deb /' "$file"

            ok "Uitgeschakeld: $file"

            log "REPO FIX: disabled $file"
        fi
    done

    section "proxmox.sources"

    if [[ -f /etc/apt/sources.list.d/proxmox.sources ]]; then
        cat /etc/apt/sources.list.d/proxmox.sources
    else
        warn "proxmox.sources bestaat niet."
    fi

    # --------------------------------------------------------------------------
    # Duplicate no-subscription repository
    # --------------------------------------------------------------------------

    if grep -q "pve-no-subscription" \
        /etc/apt/sources.list.d/proxmox.sources 2>/dev/null; then

        if [[ -f /etc/apt/sources.list.d/pve-no-subscription.list ]]; then

            rm -f /etc/apt/sources.list.d/pve-no-subscription.list

            ok "Dubbele pve-no-subscription.list verwijderd."

            log "REPO FIX: duplicate removed"
        fi

    elif [[ -f /etc/apt/sources.list.d/proxmox.sources ]]; then

        cat >> /etc/apt/sources.list.d/proxmox.sources <<'EOF'

Types: deb
URIs: http://download.proxmox.com/debian/pve
Suites: trixie
Components: pve-no-subscription
EOF

        ok "No-subscription repository toegevoegd."

        log "REPO FIX: no-subscription added"
    fi

    # --------------------------------------------------------------------------
    # Ceph enterprise repositories
    # --------------------------------------------------------------------------

    section "Ceph enterprise"

    local found_ceph=0

    while IFS= read -r -d '' file; do

        if grep -q "enterprise.proxmox.com/debian/ceph" "$file" 2>/dev/null; then

            if [[ "$file" == *.list ]]; then

                sed -i \
                    's|^deb https://enterprise.proxmox.com/debian/ceph|# deb https://enterprise.proxmox.com/debian/ceph|g' \
                    "$file"

            elif [[ "$file" == *.sources ]]; then

                sed -i \
                    '/enterprise\.proxmox\.com\/debian\/ceph/,+3 s/^Enabled: yes/Enabled: no/' \
                    "$file" 2>/dev/null || true
            fi

            ok "Ceph enterprise uitgeschakeld: $file"

            log "REPO FIX: ceph disabled $file"

            found_ceph=1
        fi

    done < <(
        find /etc/apt/sources.list.d \
            -maxdepth 1 \
            \( -name "*.sources" -o -name "*.list" \) \
            -print0 2>/dev/null
    )

    (( found_ceph == 0 )) && ok "Geen actieve Ceph enterprise repos gevonden."

    section "APT update"

    if apt-get update; then
        ok "Repository fix voltooid."
        log "REPO FIX SUCCESS"
    else
        warn "apt update rapporteerde fouten."
        log "REPO FIX APT UPDATE FAILED"
    fi
}

# ==============================================================================
# AUTO UPDATE
# ==============================================================================

run_auto_update() {

    LOG_FILE="/var/log/lxc-manager-autoupdate-$(date +%Y%m%d_%H%M%S).log"

    {
        echo "[$(ts)] === AUTO-UPDATE GESTART ==="

        echo "[$(ts)] HOST UPDATE"

        apt-get update -y

        DEBIAN_FRONTEND=noninteractive apt-get dist-upgrade -y \
            -o Dpkg::Options::="--force-confdef" \
            -o Dpkg::Options::="--force-confold"

        apt-get autoremove -y
        apt-get autoclean -y

        echo "[$(ts)] CONTAINERS UPDATE"

        while read -r ct; do

            [[ -z "$ct" ]] && continue

            if [[ "$("$PCT_BIN" status "$ct" 2>/dev/null)" =~ running ]]; then

                echo "[$(ts)] UPDATE CT $ct"

                "$PCT_BIN" exec "$ct" -- \
                    bash -c \
                    'apt-get update &&
                     apt-get -y dist-upgrade &&
                     apt-get -y autoremove &&
                     apt-get -y autoclean' \
                    || echo "[$(ts)] FAIL CT $ct"

            fi

        done < <(
            "$PCT_BIN" list 2>/dev/null |
            awk 'NR > 1 {print $1}'
        )

        # ----------------------------------------------------------------------
        # Subscription patch
        # ----------------------------------------------------------------------

        if [[ -f "$PROXMOXLIB" ]] &&
           ! subscription_patch_present; then

            if command_exists python3; then

                python3 - "$PROXMOXLIB" <<'PY' || true
import sys

path = sys.argv[1]

try:
    with open(path, "r", encoding="utf-8") as f:
        content = f.read()

    old = "function (orig_cmd) {"
    new = "function (orig_cmd) {\n\t\torig_cmd();\n\t\treturn;"

    if old in content:
        content = content.replace(old, new, 1)

        with open(path, "w", encoding="utf-8") as f:
            f.write(content)

except Exception:
    pass
PY

            fi

            if subscription_patch_present; then

                systemctl restart pveproxy.service >/dev/null 2>&1 || true

                echo "[$(ts)] SUBSCRIPTION NOTICE: opnieuw gepatcht"

            fi
        fi

        echo "[$(ts)] === AUTO-UPDATE VOLTOOID ==="

    } >> "$LOG_FILE" 2>&1
}

# ==============================================================================
# SELF UPDATE
# ==============================================================================

update_link_is_managed() {

    [[ -f "$UPDATE_PATH" ]] &&
        grep -Fxq '# Charles de Ridder - Proxmox LXC Manager' "$UPDATE_PATH" &&
        grep -Eq '^readonly INSTALL_PATH="/usr/local/bin/(charlesderidder|lxc-manager)"$' "$UPDATE_PATH"
}

ensure_update_link() {

    if [[ -L "$UPDATE_PATH" ]] &&
       [[ "$(readlink "$UPDATE_PATH")" == "$INSTALL_PATH" ]]; then
        return 0
    fi

    if [[ -e "$UPDATE_PATH" || -L "$UPDATE_PATH" ]]; then
        if ! update_link_is_managed; then
            warn "$UPDATE_PATH bestaat al en is geen herkenbare LXC Manager-installatie; niet gewijzigd."
            return 1
        fi

        if ! ln -sfnT "$INSTALL_PATH" "$UPDATE_PATH"; then
            error_msg "Oude update-opdracht kon niet worden vervangen door een snelkoppeling."
            return 1
        fi
    elif ! ln -sT "$INSTALL_PATH" "$UPDATE_PATH"; then
        error_msg "Snelkoppeling $UPDATE_PATH kon niet worden aangemaakt."
        return 1
    fi

    ok "Update-opdracht verwijst nu naar $INSTALL_PATH."
}

self_update() {

    local temp_file first_line

    title "Script bijwerken"

    if ! command_exists curl; then
        error_msg "curl is niet geïnstalleerd."
        return 1
    fi

    if ! temp_file=$(mktemp); then
        error_msg "Tijdelijk bestand kon niet worden aangemaakt."
        return 1
    fi

    info "Nieuwe versie ophalen..."

    if ! curl -fsSL "$SCRIPT_URL" |
        sed 's/\r$//' > "$temp_file"; then

        rm -f "$temp_file"

        error_msg "Download mislukt."
        return 1
    fi

    if [[ ! -s "$temp_file" ]]; then
        rm -f "$temp_file"
        error_msg "Gedownload bestand is leeg."
        return 1
    fi

    IFS= read -r first_line < "$temp_file"
    if [[ "$first_line" != '#!'*bash* ]] || ! bash -n "$temp_file"; then
        rm -f "$temp_file"
        error_msg "Gedownload bestand is geen geldig Bash-script."
        return 1
    fi

    if ! install -m 0755 "$temp_file" "$INSTALL_PATH"; then
        rm -f "$temp_file"
        error_msg "Script kon niet worden geïnstalleerd."
        return 1
    fi

    rm -f "$temp_file"

    log "SELF UPDATE FROM GITHUB"

    ok "Script bijgewerkt."

    exec "$INSTALL_PATH"
}

# ==============================================================================
# REMOTE INSTALLER
# ==============================================================================

run_remote_installer() {

    local name="$1"
    local url="$2"

    title "Installer: $name"

    if ! command_exists curl; then
        error_msg "curl is niet geïnstalleerd."
        return
    fi

    info "Installer downloaden..."
    info "URL: $url"

    echo

    bash -c "$(curl -fsSL "$url")"
}

# ==============================================================================
# APPLICATION SUPPORT
# ==============================================================================

show_cronmaster_credentials() {

    local credentials="/root/cronmaster.creds"

    title "CronMaster gegevens"

    if [[ ! -f "$credentials" ]]; then
        error_msg "CronMaster gegevensbestand niet gevonden: $credentials"
        return 1
    fi

    if ! cat -- "$credentials"; then
        error_msg "CronMaster gegevens konden niet worden gelezen."
        return 1
    fi
}

write_cronmaster_config() {

    local line

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == AUTH_PASSWORD=* ]]; then
            printf 'AUTH_PASSWORD="%s"\n' "$escaped" || return 1
        else
            printf '%s\n' "$line" || return 1
        fi
    done < "$config"
}

write_cronmaster_credentials() {

    local line found=0

    if [[ -f "$credentials" ]]; then
        while IFS= read -r line || [[ -n "$line" ]]; do
            if [[ "$line" == Password:\ * ]]; then
                if (( found == 0 )); then
                    printf 'Password: %s\n' "$password" || return 1
                    found=1
                fi
            else
                printf '%s\n' "$line" || return 1
            fi
        done < "$credentials" || return 1
    else
        printf 'CronMaster Credentials\n======================\n' || return 1
    fi

    if (( found == 0 )); then
        printf 'Password: %s\n' "$password" || return 1
    fi
}

change_cronmaster_password() {

    local LC_ALL=C
    local config="/opt/cronmaster/.env"
    local credentials="/root/cronmaster.creds"
    local password confirmation escaped line count=0
    local config_tmp credentials_tmp backup_tmp

    title "CronMaster wachtwoord aanpassen"

    if [[ ! -f "$config" || -L "$config" || -L "$credentials" ]]; then
        error_msg "CronMaster configuratie ontbreekt of gebruikt een symbolische link."
        return 1
    fi

    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" == AUTH_PASSWORD=* ]] && ((count+=1))
    done < "$config"

    if (( count != 1 )); then
        error_msg "CronMaster configuratie moet precies één AUTH_PASSWORD bevatten."
        return 1
    fi

    if ! IFS= read -r -s -p "Nieuw wachtwoord: " password; then
        echo
        error_msg "Wachtwoord kon niet worden gelezen."
        return 1
    fi
    echo
    if ! IFS= read -r -s -p "Herhaal wachtwoord: " confirmation; then
        echo
        error_msg "Bevestiging kon niet worden gelezen."
        return 1
    fi
    echo

    if [[ -z "$password" || "$password" != "$confirmation" ||
          "$password" == *[[:cntrl:]]* ]]; then
        error_msg "Wachtwoorden komen niet overeen, zijn leeg of bevatten controletekens."
        return 1
    fi

    config_tmp=$(mktemp "${config}.XXXXXX") || {
        error_msg "Tijdelijke CronMaster configuratie kon niet worden aangemaakt."
        return 1
    }
    credentials_tmp=$(mktemp "${credentials}.XXXXXX") || {
        rm -f -- "$config_tmp"
        error_msg "Tijdelijk gegevensbestand kon niet worden aangemaakt."
        return 1
    }
    backup_tmp=$(mktemp "${config}.XXXXXX") || {
        rm -f -- "$config_tmp" "$credentials_tmp"
        error_msg "Tijdelijke configuratiebackup kon niet worden aangemaakt."
        return 1
    }

    escaped=${password//\\/\\\\}
    escaped=${escaped//\"/\\\"}

    if ! write_cronmaster_config > "$config_tmp" ||
       ! write_cronmaster_credentials > "$credentials_tmp" ||
       ! cp -p -- "$config" "$backup_tmp" ||
       ! chmod 600 "$config_tmp" "$credentials_tmp" "$backup_tmp"; then
        rm -f -- "$config_tmp" "$credentials_tmp" "$backup_tmp"
        error_msg "CronMaster gegevens konden niet worden voorbereid."
        return 1
    fi

    if ! mv -f -- "$config_tmp" "$config"; then
        rm -f -- "$config_tmp" "$credentials_tmp" "$backup_tmp"
        error_msg "CronMaster configuratie kon niet worden opgeslagen."
        return 1
    fi
    if ! mv -f -- "$credentials_tmp" "$credentials"; then
        rm -f -- "$credentials_tmp"
        if ! mv -f -- "$backup_tmp" "$config"; then
            error_msg "Gegevensbestand kon niet worden opgeslagen; herstel de configuratie uit $backup_tmp."
            return 1
        fi
        error_msg "Gegevensbestand kon niet worden opgeslagen; configuratie is hersteld."
        return 1
    fi
    rm -f -- "$backup_tmp"

    if ! systemctl restart cronmaster.service; then
        error_msg "Wachtwoord opgeslagen, maar CronMaster kon niet worden herstart."
        return 1
    fi

    ok "CronMaster wachtwoord opgeslagen en dienst herstart."
}

menu_cronmaster_support() {

    local choice

    while true; do
        header
        echo "CRONMASTER ONDERSTEUNING"
        echo
        echo " 1) Gegevens bekijken"
        echo " 2) Wachtwoord aanpassen en opslaan"
        echo " 0) Terug"
        echo

        if ! read -r -p "Keuze: " choice; then
            return
        fi

        case "$choice" in
            1)
                show_cronmaster_credentials
                pause
                ;;
            2)
                change_cronmaster_password
                pause
                ;;
            0) return ;;
            *) warn "Ongeldige keuze." ;;
        esac
    done
}

menu_application_support() {

    local choice

    while true; do
        header
        echo "APPLICATIES ONDERSTEUNING"
        echo
        echo " 1) CronMaster"
        echo " 0) Terug"
        echo

        if ! read -r -p "Keuze: " choice; then
            return
        fi

        case "$choice" in
            1) menu_cronmaster_support ;;
            0) return ;;
            *) warn "Ongeldige keuze." ;;
        esac
    done
}

# ==============================================================================
# APPLICATION MENU
# ==============================================================================

menu_apps() {

    while true; do

        header

        echo "APPLICATIES INSTALLEREN"
        echo
        echo " ── Netwerk ───────────────────────────────────────────────"
        echo "  1) AdGuard Home"
        echo "  2) Pi-hole"
        echo "  3) Nginx Proxy Manager"
        echo "  4) UniFi Network Server"
        echo "  5) MQTT Broker (Mosquitto)"
        echo "  6) MyIP"
        echo "  7) WatchYourLan"
        echo "  8) CloudFlared"
        echo
        echo " ── Home / Automation ────────────────────────────────────"
        echo "  9) Home Assistant"
        echo " 10) Homey"
        echo " 11) N8N"
        echo " 12) Node-RED"
        echo " 13) EVCC"
        echo
        echo " ── Containers / Media ───────────────────────────────────"
        echo " 14) Docker"
        echo " 15) Jellyfin"
        echo " 16) Plex Media Server"
        echo " 17) Uptime Kuma"
        echo " 18) Speedtest-Tracker"
        echo " 19) Smokeping"
        echo " 20) Smokeping Manager"
        echo " 21) Watcharr"
        echo " 22) WebCheck"
        echo " 23) Vaultwarden"
        echo " 24) RustDesk Server"
        echo " 25) Netboot XYZ"
        echo
        echo " ── Tools ─────────────────────────────────────────────────"
        echo " 26) Claude AI"
        echo " 27) Proxmox Post PVE Install"
        echo " 28) ProxMenux Monitor"
        echo " 29) PegaProx"
        echo " 30) CronMaster"
        echo " 31) Cockpit"
        echo
        echo "  0) Terug"
        echo

        read -r -p "Keuze: " choice

        case "$choice" in

            1)
                run_remote_installer "AdGuard Home" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/adguard.sh"
                ;;

            2)
                run_remote_installer "Pi-hole" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/pihole.sh"
                ;;

            3)
                run_remote_installer "Nginx Proxy Manager" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/nginxproxymanager.sh"
                ;;

            4)
                run_remote_installer "UniFi Network Server" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/unifi.sh"
                ;;

            5)
                run_remote_installer "MQTT Broker" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/mosquitto.sh"
                ;;

            6)
                run_remote_installer "MyIP" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/myip.sh"
                ;;

            7)
                run_remote_installer "WatchYourLan" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/watchyourlan.sh"
                ;;

            8)
                run_remote_installer "CloudFlared" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/cloudflared.sh"
                ;;

            9)
                run_remote_installer "Home Assistant" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/homeassistant.sh"
                ;;

            10)
                run_remote_installer "Homey" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/homey.sh"
                ;;

            11)
                run_remote_installer "N8N" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/n8n.sh"
                ;;

            12)
                run_remote_installer "Node-RED" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/nodered.sh"
                ;;

            13)
                run_remote_installer "EVCC" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/evcc.sh"
                ;;

            14)
                run_remote_installer "Docker" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/docker.sh"
                ;;

            15)
                run_remote_installer "Jellyfin" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/jellyfin.sh"
                ;;

            16)
                run_remote_installer "Plex Media Server" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/plex.sh"
                ;;

            17)
                run_remote_installer "Uptime Kuma" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/uptimekuma.sh"
                ;;

            18)
                run_remote_installer "Speedtest-Tracker" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/speedtest-tracker.sh"
                ;;

            19)
                run_remote_installer "Smokeping" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/smokeping.sh"
                ;;

            20)
                wget -O install_smokeping_manager.sh \
                    "https://charlesderidder.nl/proxmoxsmokepingmanager/install_smokeping_manager.sh" &&
                chmod +x install_smokeping_manager.sh &&
                ./install_smokeping_manager.sh
                ;;

            21)
                run_remote_installer "Watcharr" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/watcharr.sh"
                ;;

            22)
                run_remote_installer "WebCheck" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/webcheck.sh"
                ;;

            23)
                run_remote_installer "Vaultwarden" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/vaultwarden.sh"
                ;;

            24)
                run_remote_installer "RustDesk Server" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/rustdesk.sh"
                ;;

            25)
                run_remote_installer "Netboot XYZ" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/netboot-xyz.sh"
                ;;

            26)
                run_remote_installer "Claude AI" \
                    "https://claude.ai/install.sh"
                ;;

            27)
                run_remote_installer "Proxmox Post PVE Install" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/tools/pve/post-pve-install.sh"
                ;;

            28)
                run_remote_installer "ProxMenux" \
                    "https://raw.githubusercontent.com/MacRimi/ProxMenux/main/install_proxmenux.sh"
                ;;

            29)
                run_remote_installer "PegaProx" \
                    "https://raw.githubusercontent.com/PegaProx/project-pegaprox/refs/heads/main/deploy.sh"
                ;;
			30)
                run_remote_installer "CronMaster" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/tools/addon/cronmaster.sh"
                ;;

            31)
                run_remote_installer "Cockpit" \
                    "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/cockpit.sh"
                ;;

            0)
                return
                ;;

            *)
                warn "Ongeldige keuze."
                ;;
        esac

        pause
    done
}

# ==============================================================================
# LOGGING
# ==============================================================================

show_general_log() {

    title "Laatste 200 regels"

    if [[ -f "$LOG_FILE" ]]; then
        tail -n 200 "$LOG_FILE"
    else
        warn "Geen algemeen logbestand."
    fi
}

search_log() {

    local term

    read -r -p "Zoekterm: " term

    [[ -z "$term" ]] && return

    if [[ -f "$LOG_FILE" ]]; then
        grep -i -- "$term" "$LOG_FILE" ||
            info "Geen matches gevonden."
    else
        warn "Logbestand bestaat niet."
    fi
}

cleanup_logs() {

    title "Algemeen logbestand opschonen"

    warn "Dit wist:"
    echo "  $LOG_FILE"

    read -r -p "Doorgaan? [ja/nee]: " answer

    [[ "$answer" != "ja" ]] && {
        info "Geannuleerd."
        return
    }

    : > "$LOG_FILE"

    ok "Logbestand opgeschoond."
}

show_autoupdate_logs() {

    title "Autoupdate logs"

    shopt -s nullglob

    local logs=(/var/log/lxc-manager-autoupdate-*.log)

    shopt -u nullglob

    if (( ${#logs[@]} == 0 )); then
        warn "Geen autoupdate logs gevonden."
        return
    fi

    local logfile

    for logfile in "${logs[@]}"; do
        printf '%-60s %s\n' \
            "$(basename "$logfile")" \
            "$(du -h "$logfile" 2>/dev/null | awk '{print $1}')"
    done
}

show_specific_autoupdate_log() {

    title "Specifiek autoupdate log"

    shopt -s nullglob

    local logs=(/var/log/lxc-manager-autoupdate-*.log)

    shopt -u nullglob

    if (( ${#logs[@]} == 0 )); then
        warn "Geen autoupdate logs gevonden."
        return
    fi

    local i=1
    local logfile

    for logfile in "${logs[@]}"; do
        printf '%2d) %s\n' "$i" "$(basename "$logfile")"
        ((i++))
    done

    echo

    local choice
    read -r -p "Kies lognummer: " choice

    if [[ "$choice" =~ ^[0-9]+$ ]] &&
       (( choice >= 1 && choice <= ${#logs[@]} )); then

        logfile="${logs[$((choice-1))]}"

        header
        cat "$logfile"

    else

        warn "Ongeldige keuze."
    fi
}

delete_autoupdate_logs() {

    title "Autoupdate logs verwijderen"

    shopt -s nullglob

    local logs=(/var/log/lxc-manager-autoupdate-*.log)

    shopt -u nullglob

    if (( ${#logs[@]} == 0 )); then
        warn "Geen autoupdate logs."
        return
    fi

    warn "Dit verwijdert ${#logs[@]} logbestand(en)."

    read -r -p "Doorgaan? [ja/nee]: " answer

    if [[ "$answer" == "ja" ]]; then

        rm -f -- "${logs[@]}"

        ok "Autoupdate logs verwijderd."

    else

        info "Geannuleerd."
    fi
}

menu_logging() {

    while true; do

        header

        echo "LOGGING & DIAGNOSE"
        echo
        echo " 1) Laatste 200 regels"
        echo " 2) Zoeken in logbestand"
        echo " 3) Algemeen log opschonen"
        echo " 4) Autoupdate logs bekijken"
        echo " 5) Specifiek autoupdate log openen"
        echo " 6) Alle autoupdate logs verwijderen"
        echo
        echo " 0) Terug"
        echo

        read -r -p "Keuze: " choice

        case "$choice" in

            1)
                show_general_log
                pause
                ;;

            2)
                search_log
                pause
                ;;

            3)
                cleanup_logs
                pause
                ;;

            4)
                show_autoupdate_logs
                pause
                ;;

            5)
                show_specific_autoupdate_log
                pause
                ;;

            6)
                delete_autoupdate_logs
                pause
                ;;

            0)
                return
                ;;

            *)
                warn "Ongeldige keuze."
                sleep 0.5
                ;;
        esac
    done
}

# ==============================================================================
# HOST CLEANUP
# ==============================================================================

show_cleanup_disk_usage() {

    title "Schijfruimte controleren"

    section "Bestandssystemen"
    if ! df -h / /var/log /var/cache/apt/archives; then
        error_msg "Schijfruimte kon niet volledig worden gecontroleerd."
    fi

    section "Ruimtegebruik"
    if ! du -sh /var/log /var/cache/apt/archives; then
        error_msg "Ruimtegebruik kon niet volledig worden gecontroleerd."
    fi

    if command_exists journalctl; then
        section "Systemd journal"
        if ! journalctl --disk-usage; then
            error_msg "Journalgebruik kon niet worden gecontroleerd."
        fi
    fi
}

cleanup_old_logs() {

    local list_file answer
    local -a files=()

    title "Oude logbestanden verwijderen"

    if ! list_file=$(mktemp); then
        error_msg "Tijdelijke bestandenlijst kon niet worden aangemaakt."
        return 1
    fi

    if ! find /var/log -maxdepth 1 -type f \
        -regextype posix-extended \
        \( -name '*.gz' -o -name '*.old' -o -regex '.*/[^/]+\.[0-9]+' \) \
        -print0 > "$list_file"; then
        error_msg "Oude logbestanden konden niet worden opgezocht."
        rm -f -- "$list_file"
        return 1
    fi

    if ! mapfile -d '' -t files < "$list_file"; then
        error_msg "De bestandenlijst kon niet worden gelezen."
        rm -f -- "$list_file"
        return 1
    fi
    if ! rm -f -- "$list_file"; then
        error_msg "De tijdelijke bestandenlijst kon niet worden verwijderd."
        return 1
    fi

    if (( ${#files[@]} == 0 )); then
        info "Geen oude logbestanden gevonden in /var/log."
        return
    fi

    echo "Gevonden bestanden in /var/log:"
    printf '  %q\n' "${files[@]}"
    if ! du -sch -- "${files[@]}"; then
        error_msg "Bestandsgrootte kon niet worden bepaald; niets verwijderd."
        return 1
    fi

    warn "Deze logbestanden worden definitief verwijderd."
    read -r -p "Verwijderen? [ja/nee]: " answer

    if [[ "$answer" != "ja" ]]; then
        info "Geannuleerd."
        return
    fi

    if rm -- "${files[@]}"; then
        log "OLD LOG FILES REMOVED: ${#files[@]}"
        ok "Oude logbestanden verwijderd."
    else
        error_msg "Niet alle oude logbestanden konden worden verwijderd."
        log "OLD LOG FILE CLEANUP FAILED"
        return 1
    fi
}

cleanup_unused_packages() {

    local answer

    title "Ongebruikte pakketten verwijderen"

    echo "Controle van pakketten die APT wil verwijderen:"
    if ! apt-get -s autoremove; then
        error_msg "De controle van ongebruikte pakketten is mislukt."
        return 1
    fi

    warn "Controleer de lijst, vooral Proxmox- en kernelpakketten."
    read -r -p "APT autoremove starten? [ja/nee]: " answer

    if [[ "$answer" != "ja" ]]; then
        info "Geannuleerd."
        return
    fi

    if apt-get autoremove; then
        log "HOST APT AUTOREMOVE SUCCESS"
        ok "APT autoremove voltooid."
    else
        error_msg "APT autoremove is afgebroken of mislukt."
        log "HOST APT AUTOREMOVE FAILED"
        return 1
    fi
}

cleanup_apt_cache() {

    title "APT cache opruimen"

    echo "Dit verwijdert gecachte pakketten."

    read -r -p "Doorgaan? [ja/nee]: " answer

    [[ "$answer" != "ja" ]] && {
        info "Geannuleerd."
        return
    }

    apt-get clean -y
    apt-get autoclean -y

    ok "APT cache opgeruimd."
}

cleanup_tmp() {

    title "Tijdelijke bestanden"

    warn "Bestanden in /tmp ouder dan 1 dag worden verwijderd."

    read -r -p "Doorgaan? [ja/nee]: " answer

    [[ "$answer" != "ja" ]] && {
        info "Geannuleerd."
        return
    }

    find /tmp \
        -mindepth 1 \
        -mtime +1 \
        -delete 2>/dev/null || true

    ok "Tijdelijke bestanden verwijderd."
}

cleanup_docker_lxc_leftovers() {

    local removed=0
    local ct
    local dir
    local vmid
    local file

    title "Docker / LXC / VM restanten"

    # --------------------------------------------------------------------------
    # Docker
    # --------------------------------------------------------------------------

    section "Docker"

    if command_exists docker; then

        docker system df 2>/dev/null || true

        echo

        read -r -p \
            "docker system prune -af --volumes uitvoeren? [ja/nee]: " answer

        if [[ "$answer" == "ja" ]]; then

            docker system prune -af --volumes

            ok "Docker restanten verwijderd."

            removed=1

        else

            info "Docker overgeslagen."
        fi

    else

        info "Docker niet geïnstalleerd."
    fi

    # --------------------------------------------------------------------------
    # LXC
    # --------------------------------------------------------------------------

    section "LXC restanten"

    local -a orphans=()

    shopt -s nullglob

    for dir in /var/lib/lxc/*/; do

        ct=$(basename "$dir")

        if [[ ! -f "/etc/pve/lxc/${ct}.conf" ]]; then
            orphans+=("$ct")
        fi

    done

    shopt -u nullglob

    if (( ${#orphans[@]} == 0 )); then

        ok "Geen LXC-restanten gevonden."

    else

        warn "LXC-restanten:"
        printf '  %s\n' "${orphans[@]}"

        read -r -p "Deze verwijderen? [ja/nee]: " answer

        if [[ "$answer" == "ja" ]]; then

            for ct in "${orphans[@]}"; do

                rm -rf -- "/var/lib/lxc/$ct"

                log "LXC RESTANT REMOVED: $ct"

            done

            ok "LXC-restanten verwijderd."

            removed=1
        fi
    fi

    # --------------------------------------------------------------------------
    # VM
    # --------------------------------------------------------------------------

    section "VM restanten"

    local -a vm_orphans=()

    shopt -s nullglob

    for file in /var/lib/vz/images/*/*; do

        [[ -f "$file" ]] || continue

        vmid=$(basename "$(dirname "$file")")

        if [[ ! -f "/etc/pve/qemu-server/${vmid}.conf" ]]; then
            vm_orphans+=("$file")
        fi

    done

    shopt -u nullglob

    if (( ${#vm_orphans[@]} == 0 )); then

        ok "Geen losse VM-diskbestanden gevonden."

    else

        warn "Losse VM-diskbestanden:"

        printf '  %s\n' "${vm_orphans[@]}"

        read -r -p "Deze verwijderen? [ja/nee]: " answer

        if [[ "$answer" == "ja" ]]; then

            for file in "${vm_orphans[@]}"; do

                rm -f -- "$file"

                log "VM RESTANT REMOVED: $file"

            done

            ok "VM-restanten verwijderd."

            removed=1
        fi
    fi

    (( removed == 0 )) &&
        info "Er is niets verwijderd."
}

cleanup_journalctl() {

    title "Journalctl verkleinen"

    journalctl --disk-usage 2>/dev/null || true

    echo

    read -r -p "Journal verkleinen tot maximaal 100M? [ja/nee]: " answer

    [[ "$answer" != "ja" ]] && {
        info "Geannuleerd."
        return
    }

    journalctl --vacuum-size=100M

    ok "Journal verkleind."
}

cleanup_old_kernels() {

    local current_kernel inventory boot_kernels status want pkg name version
    local fallback="" answer simulation action simulated_pkg extra
    local -a packages=() versions=() old_pkgs=()
    local -A protected=() candidates=() simulated=()
    local i

    title "Oude kernels verwijderen"

    if ! current_kernel=$(uname -r); then
        error_msg "De actieve kernel kon niet worden bepaald."
        return 1
    fi

    info "Actieve kernel: $current_kernel"

    if ! command_exists proxmox-boot-tool; then
        error_msg "proxmox-boot-tool ontbreekt; bootkernels kunnen niet worden gecontroleerd."
        return 1
    fi

    if ! boot_kernels=$(proxmox-boot-tool kernel list); then
        error_msg "Geselecteerde bootkernels konden niet worden gecontroleerd."
        return 1
    fi
    if [[ "$boot_kernels" != *"Manually selected kernels:"* ||
          "$boot_kernels" != *"Automatically selected kernels:"* ]]; then
        error_msg "Onverwachte uitvoer van proxmox-boot-tool; niets verwijderd."
        return 1
    fi

    protected["$current_kernel"]=1
    while IFS= read -r version; do
        if [[ "$version" =~ ^[0-9][-a-z0-9.+~]*-pve$ ]]; then
            protected["$version"]=1
        fi
    done <<< "$boot_kernels"

    if ! inventory=$(dpkg-query -W -f='${db:Status-Status}\t${db:Status-Want}\t${binary:Package}\n'); then
        error_msg "Geïnstalleerde pakketten konden niet worden gecontroleerd."
        return 1
    fi

    local current_found=0
    while read -r status want pkg; do
        [[ "$status" == "installed" ]] || continue
        name=${pkg%%:*}
        if [[ ! "$name" =~ ^(proxmox-kernel|pve-kernel)-([0-9][-a-z0-9.+~]*-pve)(-signed)?$ ]]; then
            continue
        fi
        version=${BASH_REMATCH[2]}
        packages+=("$pkg")
        versions+=("$version")
        [[ "$version" == "$current_kernel" ]] && current_found=1
        [[ "$want" == "hold" ]] && protected["$version"]=1

        if dpkg --compare-versions "$version" lt "$current_kernel" &&
           { [[ -z "$fallback" ]] || dpkg --compare-versions "$version" gt "$fallback"; }; then
            fallback=$version
        fi
    done <<< "$inventory"

    if (( current_found == 0 )); then
        error_msg "Het geïnstalleerde pakket van de actieve Proxmox-kernel is niet gevonden; niets verwijderd."
        return 1
    fi

    if [[ -n "$fallback" ]]; then
        protected["$fallback"]=1
        info "Reservekernel behouden: $fallback"
    fi

    for i in "${!packages[@]}"; do
        version=${versions[$i]}
        if [[ -z "${protected[$version]+x}" ]] &&
           dpkg --compare-versions "$version" lt "$current_kernel"; then
            old_pkgs+=("${packages[$i]}")
            candidates["${packages[$i]}"]=1
        fi
    done

    if (( ${#old_pkgs[@]} == 0 )); then
        info "Geen oude Proxmox-kernels gevonden die veilig kunnen worden verwijderd."
        return
    fi

    echo
    echo "Kandidaatpakketten:"
    printf '  %s\n' "${old_pkgs[@]}"

    echo
    echo "APT-controle:"
    if ! simulation=$(LC_ALL=C apt-get -s purge -- "${old_pkgs[@]}"); then
        error_msg "APT kon de verwijdering niet simuleren; niets verwijderd."
        return 1
    fi
    printf '%s\n' "$simulation"

    while read -r action simulated_pkg extra; do
        [[ "$action" == "Remv" || "$action" == "Purg" ]] || continue
        if [[ -z "${candidates[$simulated_pkg]+x}" ]]; then
            error_msg "APT wil ook $simulated_pkg verwijderen; niets verwijderd."
            return 1
        fi
        simulated["$simulated_pkg"]=1
    done <<< "$simulation"

    for pkg in "${old_pkgs[@]}"; do
        if [[ -z "${simulated[$pkg]+x}" ]]; then
            error_msg "APT bevestigt de verwijdering van $pkg niet; niets verwijderd."
            return 1
        fi
    done

    read -r -p "Verwijderen? [ja/nee]: " answer

    if [[ "$answer" != "ja" ]]; then
        info "Geannuleerd."
        return
    fi

    if apt-get purge -- "${old_pkgs[@]}"; then
        log "OLD PROXMOX KERNELS REMOVED: ${old_pkgs[*]}"
        ok "Oude Proxmox-kernels verwijderd."
    else
        error_msg "Verwijderen van oude kernels afgebroken of mislukt."
        log "OLD PROXMOX KERNEL REMOVAL FAILED"
        return 1
    fi
}

# ==============================================================================
# CLEANUP MENU
# ==============================================================================

menu_cleanup() {

    while true; do

        header

        echo "OPSCHONEN"
        echo
        echo " 1) Logs opschonen"
        echo " 2) APT cache opruimen"
        echo " 3) Tijdelijke bestanden (/tmp)"
        echo " 4) Docker / LXC / VM restanten"
        echo " 5) Journalctl verkleinen"
        echo " 6) Oude kernels/pakketten"
        echo " 7) Oude logbestanden verwijderen"
        echo " 8) Schijfruimte controleren"
        echo " 9) Ongebruikte pakketten verwijderen"
        echo
        echo " 0) Terug"
        echo

        read -r -p "Keuze: " choice

        case "$choice" in

            1)
                cleanup_logs
                pause
                ;;

            2)
                cleanup_apt_cache
                pause
                ;;

            3)
                cleanup_tmp
                pause
                ;;

            4)
                cleanup_docker_lxc_leftovers
                pause
                ;;

            5)
                cleanup_journalctl
                pause
                ;;

            6)
                cleanup_old_kernels
                pause
                ;;

            7)
                cleanup_old_logs
                pause
                ;;

            8)
                show_cleanup_disk_usage
                pause
                ;;

            9)
                cleanup_unused_packages
                pause
                ;;

            0)
                return
                ;;

            *)
                warn "Ongeldige keuze."
                sleep 0.5
                ;;
        esac
    done
}

# ==============================================================================
# MAINTENANCE MENU
# ==============================================================================

menu_maintenance() {

    while true; do

        header

        echo "ONDERHOUD & BEHEER"
        echo

        echo " ── Host ─────────────────────────────────────────────────"
        echo "  1) Tijdzone controleren"
        echo "  2) Proxmox host updaten"
        echo "  3) Repository problemen fixen"
        echo
        echo " ── Containers ───────────────────────────────────────────"
        echo "  4) Alle containers updaten"
        echo "  5) Enkele container updaten"
        echo "  6) Alle containers opschonen"
        echo "  7) Enkele container opschonen"
        echo "  8) Schijfruimte toevoegen"
        echo "  9) Schijfruimte controleren"
        echo
        echo " ── Proxmox GUI ──────────────────────────────────────────"
        echo " 10) Subscription melding verwijderen"
        echo " 11) Subscription melding herstellen"
        echo
        echo " ── Volledige update ─────────────────────────────────────"
        echo " 12) Host + alle draaiende containers updaten"
        echo
        echo " ── Backup & Diagnose ────────────────────────────────────"
        echo " 13) Backup overzicht & diagnose"
        echo
        echo "  0) Terug"
        echo

        read -r -p "Keuze: " choice

        case "$choice" in

            1)
                check_timezone
                pause
                ;;

            2)
                update_proxmox_host
                pause
                ;;

            3)
                fix_repositories
                pause
                ;;

            4)
                update_all_cts
                pause
                ;;

            5)

                local ct

                read -r -p "CTID: " ct

                update_single_ct "$ct"

                pause
                ;;

            6)
                cleanup_all_cts
                pause
                ;;

            7)

                local ct

                read -r -p "CTID: " ct

                cleanup_single_ct "$ct"

                pause
                ;;

            8)
                resize_ct_disk
                pause
                ;;

            9)
                check_ct_disk_usage
                pause
                ;;

            10)
                remove_subscription_notice
                pause
                ;;

            11)
                restore_subscription_notice
                pause
                ;;

            12)
                update_full_system
                pause
                ;;

            13)
                menu_backups
                ;;

            0)
                return
                ;;

            *)
                warn "Ongeldige keuze."
                sleep 0.5
                ;;
        esac
    done
}

# ==============================================================================
# HOST / CONTAINER MENU
# ==============================================================================

menu_host_containers() {

    while true; do

        header

        echo "HOST & CONTAINERS"
        echo
        echo " 1) Host status"
        echo " 2) LXC overzicht"
        echo " 3) LXC schijfruimte"
        echo " 4) Container updaten"
        echo " 5) Container opschonen"
        echo
        echo " 0) Terug"
        echo

        read -r -p "Keuze: " choice

        case "$choice" in

            1)

                show_dashboard

                pause
                ;;

            2)

                title "LXC overzicht"

                load_container_cache

                printf '%-8s %-30s %-12s\n' "CTID" "Naam" "Status"
                printf '%-8s %-30s %-12s\n' "--------" "------------------------------" "------------"

                local ct

                for ct in "${CT_LIST[@]}"; do
                    printf '%-8s %-30.30s %-12s\n' \
                        "$ct" \
                        "${CT_NAME[$ct]}" \
                        "${CT_STATUS[$ct]}"
                done

                pause
                ;;

            3)
                check_ct_disk_usage
                pause
                ;;

            4)

                local ct

                read -r -p "CTID: " ct

                update_single_ct "$ct"

                pause
                ;;

            5)

                local ct

                read -r -p "CTID: " ct

                cleanup_single_ct "$ct"

                pause
                ;;

            0)
                return
                ;;

            *)
                warn "Ongeldige keuze."
                sleep 0.5
                ;;
        esac
    done
}

# ==============================================================================
# MAIN MENU
# ==============================================================================

main_menu() {

    while true; do

        header

        echo

        echo " ── Beheer ────────────────────────────────────────────────"
        echo " 1) Host & Containers"
        echo " 2) Onderhoud & Beheer"
        echo " 3) Backup & Diagnose"
        echo
        echo " ── Installatie ───────────────────────────────────────────"
        echo " 4) Applicaties installeren"
        echo " 7) Applicaties ondersteuning"
        echo
        echo " ── Systeem ──────────────────────────────────────────────"
        echo " 5) Opschonen"
        echo " 6) Logging & Diagnose"
        echo
        echo " ── Script ────────────────────────────────────────────────"
        echo " U) Script bijwerken"
        echo
        echo " Q) Afsluiten"
        echo

        if ! IFS= read -r -p "Keuze: " choice; then
            clear
            echo "Geen interactieve invoer beschikbaar. Start het menu met: lxc-manager"
            exit 1
        fi

        case "$choice" in

            1)
                menu_host_containers
                ;;

            2)
                menu_maintenance
                ;;

            3)
                menu_backups
                ;;

            4)
                menu_apps
                ;;

            7)
                menu_application_support
                ;;

            5)
                menu_cleanup
                ;;

            6)
                menu_logging
                ;;

            [Uu])
                self_update
                pause
                ;;

            [Qq]|0)
                clear
                echo "Proxmox LXC Manager afgesloten."
                exit 0
                ;;

            *)
                warn "Ongeldige keuze."
                sleep 0.5
                ;;
        esac
    done
}

# ==============================================================================
# AUTO UPDATE MODE
# ==============================================================================

if [[ "${1:-}" == "--auto-update" ]]; then
    run_auto_update
    exit 0
fi

# ==============================================================================
# START
# ==============================================================================

mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true

touch "$LOG_FILE" 2>/dev/null || true

if [[ "$0" -ef "$INSTALL_PATH" ]]; then
    if ! ensure_update_link; then
        warn "Controleer welk commando wordt gestart met: type -a update"
        if [[ -t 0 ]]; then
            pause
        fi
    fi
fi

if [[ ! -t 0 ]]; then
    echo "Ongeldige uitvoering: LXC Manager vereist een interactieve terminal."
    echo "Start het menu met: lxc-manager"
    exit 1
fi

main_menu