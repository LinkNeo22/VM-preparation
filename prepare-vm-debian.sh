#!/usr/bin/env bash
# prepare-vm-debian.sh
# Prépare une VM Debian destinée à héberger des services/containers.
# Debian 12 (Bookworm) et Debian 13 (Trixie).

set -Eeuo pipefail

SCRIPT_NAME="prepare-vm-debian.sh"
LOG_FILE="/var/log/prepare-vm-debian.log"
CONFIG_DIR="/etc/prepare-vm-debian"
NFS_STATE_FILE="$CONFIG_DIR/nfs-mounts.tsv"
NFS_SERVER_FILE="$CONFIG_DIR/nfs-server.default"
DOCKER_NFS_DROPIN="/etc/systemd/system/docker.service.d/10-prepare-vm-nfs.conf"

CALLER_USER="${PREPARE_VM_CALLER:-${SUDO_USER:-}}"

# -----------------------------------------------------------------------------
# Couleurs et messages
# -----------------------------------------------------------------------------
if [[ -t 1 ]]; then
    C_RESET=$'\033[0m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_BLUE=$'\033[34m'
else
    C_RESET=""
    C_RED=""
    C_GREEN=""
    C_YELLOW=""
    C_BLUE=""
fi

info()    { printf '%s[INFO]%s %s\n' "$C_BLUE" "$C_RESET" "$*"; }
success() { printf '%s[OK]%s %s\n' "$C_GREEN" "$C_RESET" "$*"; }
warn()    { printf '%s[ATTENTION]%s %s\n' "$C_YELLOW" "$C_RESET" "$*"; }
error()   { printf '%s[ERREUR]%s %s\n' "$C_RED" "$C_RESET" "$*" >&2; }

ask_yes_no() {
    local prompt="$1"
    local default="${2:-n}"
    local answer=""
    local hint="o/N"
    [[ "$default" == "o" ]] && hint="O/n"

    while true; do
        read -r -p "$prompt [$hint] : " answer || return 1
        answer="${answer,,}"
        if [[ -z "$answer" ]]; then
            [[ "$default" == "o" ]] && return 0 || return 1
        fi
        case "$answer" in
            o|oui|y|yes) return 0 ;;
            n|non|no) return 1 ;;
            *) echo "Réponds par oui ou non." ;;
        esac
    done
}

pause() {
    read -r -p "Appuie sur Entrée pour revenir au menu..." _ || true
}

# -----------------------------------------------------------------------------
# Élévation de privilèges : le script peut être démarré par un utilisateur
# standard. Il se relance en root avec sudo, ou demande le mot de passe root
# via su si sudo n'est pas utilisable.
# -----------------------------------------------------------------------------
become_root() {
    if [[ "${EUID}" -eq 0 ]]; then
        return 0
    fi

    local script_path command_line original_user
    script_path="$(readlink -f -- "$0")"
    original_user="${CALLER_USER:-${USER:-}}"

    if command -v sudo >/dev/null 2>&1 && sudo -v; then
        exec sudo -E bash "$script_path" "$@"
    fi

    if command -v su >/dev/null 2>&1; then
        printf -v command_line '%q ' "$script_path" "$@"
        if [[ -n "$original_user" ]]; then
            exec su -c "PREPARE_VM_CALLER=$(printf '%q' "$original_user") bash $command_line" root
        else
            exec su -c "bash $command_line" root
        fi
    fi

    error "Impossible d'obtenir les droits root. Installe sudo ou utilise su."
    exit 1
}

become_root "$@"

# Le journal est créé après l'élévation en root.
mkdir -p /var/log
 touch "$LOG_FILE"
chmod 600 "$LOG_FILE"
exec > >(tee -a "$LOG_FILE") 2>&1

on_error() {
    local exit_code=$?
    local error_line="${BASH_LINENO[0]:-$LINENO}"
    error "Une commande a échoué (code ${exit_code}, ligne ${error_line}). Consulte ${LOG_FILE}."
    exit "$exit_code"
}
trap on_error ERR

# -----------------------------------------------------------------------------
# Détection Debian
# -----------------------------------------------------------------------------
if [[ ! -r /etc/os-release ]]; then
    error "Impossible de lire /etc/os-release."
    exit 1
fi

# shellcheck disable=SC1091
source /etc/os-release
if [[ "${ID:-}" != "debian" ]]; then
    error "Ce script est prévu pour Debian uniquement (système détecté : ${PRETTY_NAME:-inconnu})."
    exit 1
fi

DEBIAN_VERSION="${VERSION_ID:-0}"
DEBIAN_CODENAME="${VERSION_CODENAME:-}"
if [[ -z "$DEBIAN_CODENAME" ]]; then
    error "Impossible de déterminer le nom de version Debian."
    exit 1
fi

case "$DEBIAN_VERSION" in
    12*|13*) ;;
    *)
        error "Versions prises en charge : Debian 12 et Debian 13. Version détectée : $DEBIAN_VERSION"
        exit 1
        ;;
esac

mkdir -p "$CONFIG_DIR"
touch "$NFS_STATE_FILE"
chmod 700 "$CONFIG_DIR"
chmod 600 "$NFS_STATE_FILE"

# -----------------------------------------------------------------------------
# Utilisateur appelant : installation de sudo et ajout au groupe sudo.
# Si le script est lancé directement depuis une session root, il demande le
# compte non-root à ajouter.
# -----------------------------------------------------------------------------
ensure_sudo_user() {
    local target_user="${CALLER_USER:-}"

    if [[ -z "$target_user" || "$target_user" == "root" ]]; then
        echo
        info "Le script tourne en root sans utilisateur appelant détecté."
        read -r -p "Nom du compte non-root à ajouter au groupe sudo (vide pour ignorer) : " target_user || true
    fi

    if [[ -z "$target_user" ]]; then
        warn "Aucun utilisateur n'a été ajouté au groupe sudo."
        return 0
    fi

    if ! getent passwd "$target_user" >/dev/null 2>&1; then
        warn "Le compte '$target_user' n'existe pas. Impossible de l'ajouter à sudo."
        return 0
    fi

    if [[ "$target_user" == "root" ]]; then
        warn "Le compte root n'a pas besoin d'être ajouté au groupe sudo."
        return 0
    fi

    if ! dpkg-query -W -f='${Status}' sudo 2>/dev/null | grep -q 'install ok installed'; then
        info "Installation du paquet sudo..."
        apt-get update
        DEBIAN_FRONTEND=noninteractive apt-get install -y sudo
    fi

    if ! getent group sudo >/dev/null 2>&1; then
        groupadd sudo
    fi

    if id -nG "$target_user" | tr ' ' '\n' | grep -qx sudo; then
        success "'$target_user' appartient déjà au groupe sudo."
    else
        usermod -aG sudo "$target_user"
        success "'$target_user' a été ajouté au groupe sudo. Une reconnexion sera nécessaire pour prendre en compte le groupe."
    fi
}

# -----------------------------------------------------------------------------
# APT / mises à jour
# -----------------------------------------------------------------------------
apt_update_upgrade() {
    echo
    info "Actualisation des dépôts et mise à niveau complète de Debian..."
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get -y \
        -o Dpkg::Options::=--force-confdef \
        -o Dpkg::Options::=--force-confold \
        full-upgrade
    DEBIAN_FRONTEND=noninteractive apt-get -y autoremove --purge
    apt-get clean
    success "Le système est à jour. Aucun redémarrage automatique n'a été effectué."
}

package_available() {
    local package="$1"
    local candidate
    candidate="$(apt-cache policy "$package" 2>/dev/null | awk '/Candidate:/ {print $2; exit}')"
    [[ -n "$candidate" && "$candidate" != "(none)" ]]
}

install_package_list() {
    local -a packages=()
    local package
    for package in "$@"; do
        if package_available "$package"; then
            packages+=("$package")
        else
            warn "Paquet indisponible dans les dépôts configurés : $package (ignoré)."
        fi
    done

    if ((${#packages[@]} == 0)); then
        warn "Aucun paquet disponible à installer dans cette sélection."
        return 0
    fi

    apt-get install -y "${packages[@]}"
}

install_essential_tools() {
    echo
    info "Installation des outils essentiels..."
    apt-get update
    install_package_list \
        curl wget git nano htop btop unzip zip rsync \
        iproute2 iputils-ping dnsutils net-tools traceroute \
        nfs-common sudo
    success "Installation des outils essentiels terminée."
}

# -----------------------------------------------------------------------------
# Mises à jour automatiques de tous les paquets des dépôts Debian configurés
# pour la version stable courante (pas seulement les mises à jour de sécurité).
# Les redémarrages automatiques sont désactivés.
# -----------------------------------------------------------------------------
configure_automatic_updates() {
    echo
    info "Configuration des mises à jour automatiques..."
    apt-get update
    apt-get install -y unattended-upgrades

    # Sauvegarde les réglages APT déjà présents avant de les remplacer.
    for config_file in \
        /etc/apt/apt.conf.d/52prepare-vm-unattended-upgrades \
        /etc/apt/apt.conf.d/20auto-upgrades; do
        if [[ -f "$config_file" && ! -f "${config_file}.prepare-vm.bak" ]]; then
            cp -a "$config_file" "${config_file}.prepare-vm.bak"
        fi
    done

    cat > /etc/apt/apt.conf.d/52prepare-vm-unattended-upgrades <<EOF_UPGRADES
// Configuration créée par $SCRIPT_NAME
// Mises à jour de la version Debian installée : base, updates et sécurité.
// Les identifiants origin/label suivent les métadonnées des dépôts Debian.
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Origins-Pattern {
    "origin=Debian,codename=${DEBIAN_CODENAME},label=Debian";
    "origin=Debian,codename=${DEBIAN_CODENAME},label=Debian-Security";
    "origin=Debian,codename=${DEBIAN_CODENAME}-updates,label=Debian";
    "origin=Debian,codename=${DEBIAN_CODENAME}-security,label=Debian-Security";
};
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Dependencies "false";
EOF_UPGRADES

    cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF_PERIODIC'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF_PERIODIC

    systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
    success "Mises à jour automatiques activées pour les dépôts Debian configurés."
    info "Aucun redémarrage automatique n'est autorisé. Consulte /var/log/unattended-upgrades/ pour les journaux."
}

# -----------------------------------------------------------------------------
# Docker depuis les dépôts officiels Debian (APT), sans ajouter le dépôt Docker.
# Le paquet docker-buildx est ajouté uniquement s'il existe pour cette version.
# -----------------------------------------------------------------------------
install_docker() {
    echo
    info "Installation de Docker depuis les dépôts officiels Debian..."
    apt-get update

    if ! package_available docker.io; then
        error "Le paquet obligatoire docker.io est introuvable dans les dépôts APT configurés."
        return 1
    fi

    local -a docker_packages=(docker.io)

    if package_available docker-compose; then
        docker_packages+=(docker-compose)
    else
        warn "Le paquet docker-compose est indisponible ; Compose ne sera pas installé par APT."
    fi

    if package_available docker-buildx; then
        docker_packages+=(docker-buildx)
    else
        warn "docker-buildx est indisponible dans les dépôts de cette version Debian."
    fi

    apt-get install -y "${docker_packages[@]}"

    if ! command -v docker >/dev/null 2>&1; then
        error "Le paquet docker.io a été traité, mais la commande docker reste introuvable."
        return 1
    fi

    if ! systemctl enable --now docker; then
        error "Impossible d'activer ou de démarrer le service Docker."
        return 1
    fi
    if ! systemctl is-active --quiet docker; then
        error "Le service Docker n'est pas actif après son installation."
        return 1
    fi

    success "Docker est installé et son service est actif."
    docker --version || true

    if docker compose version >/dev/null 2>&1; then
        docker compose version || true
    elif command -v docker-compose >/dev/null 2>&1; then
        docker-compose version || true
    else
        warn "Docker fonctionne, mais aucune commande Compose n'a été détectée."
    fi

    if ask_yes_no "Souhaites-tu installer Portainer Agent sur cette VM maintenant ?" "n"; then
        install_portainer_agent
    fi
}

install_portainer_agent() {
    echo
    if ! command -v docker >/dev/null 2>&1 || ! systemctl is-active --quiet docker; then
        warn "Docker n'est pas installé ou son service n'est pas actif. Installe Docker avant Portainer Agent."
        return 0
    fi

    local agent_version existing_state
    read -r -p "Version exacte de ton Portainer Server (ex. 2.33.6) : " agent_version || true
    if [[ -z "$agent_version" ]]; then
        warn "Aucune version saisie ; installation de Portainer Agent annulée."
        return 0
    fi
    if [[ ! "$agent_version" =~ ^[A-Za-z0-9._-]+$ ]]; then
        error "Format de version invalide. Exemple attendu : 2.33.6"
        return 0
    fi

    info "Portainer Agent sera installé avec le tag portainer/agent:$agent_version."
    warn "La documentation Portainer recommande de faire correspondre la version de l'Agent à celle du serveur Portainer."

    existing_state="$(docker container inspect -f '{{.State.Status}}' portainer_agent 2>/dev/null || true)"
    if [[ -n "$existing_state" ]]; then
        warn "Un conteneur nommé portainer_agent existe déjà (état : $existing_state)."
        if ! ask_yes_no "Le supprimer et le recréer avec la version $agent_version ?" "n"; then
            info "Conteneur Portainer Agent existant conservé."
            return 0
        fi
        docker rm -f portainer_agent
    fi

    docker pull "portainer/agent:$agent_version"
    docker run -d \
        --name portainer_agent \
        --restart=always \
        -p 9001:9001 \
        -v /var/run/docker.sock:/var/run/docker.sock \
        -v /var/lib/docker/volumes:/var/lib/docker/volumes \
        -v /:/host \
        "portainer/agent:$agent_version"

    if ! docker container inspect -f '{{.State.Running}}' portainer_agent 2>/dev/null | grep -qx true; then
        error "Le conteneur Portainer Agent a été créé, mais il n'est pas en cours d'exécution."
        return 1
    fi

    success "Portainer Agent est démarré sur le port TCP 9001."
    info "Ajoute cette VM dans Portainer avec l'adresse IP/DNS de cette machine et le port 9001."
    warn "Docker publie par défaut le port 9001 sur toutes les interfaces. Ne l'expose pas sur Internet ; limite son accès au réseau d'administration ou au VPN."
    warn "Aucune règle de pare-feu n'a été modifiée."
}

# -----------------------------------------------------------------------------
# NFS : plusieurs exports possibles par VM. Les montages sont persistants dans
# /etc/fstab. Le mode automount évite de bloquer le démarrage si le serveur NFS
# est éteint ; le montage se déclenche au premier accès.
# -----------------------------------------------------------------------------
valid_nfs_server() {
    local server="$1"
    [[ "$server" =~ ^[A-Za-z0-9._-]+$ || "$server" =~ ^\[[0-9A-Fa-f:]+\]$ ]]
}

valid_simple_path() {
    local path="$1"
    [[ "$path" =~ ^/[A-Za-z0-9._/-]+$ ]] || return 1
    [[ ! "$path" =~ /\.\.?(/|$) ]] || return 1
    return 0
}

refresh_docker_nfs_dependency() {
    local -a docker_mounts=()
    local mountpoint source docker_used managed mode

    if [[ -f "$NFS_STATE_FILE" ]]; then
        while IFS=$'\t' read -r mountpoint source docker_used managed mode; do
            [[ -n "${mountpoint:-}" ]] || continue
            [[ "${docker_used:-no}" == "yes" ]] && docker_mounts+=("$mountpoint")
        done < "$NFS_STATE_FILE"
    fi

    if ((${#docker_mounts[@]} == 0)); then
        rm -f "$DOCKER_NFS_DROPIN"
    else
        mkdir -p "$(dirname "$DOCKER_NFS_DROPIN")"
        {
            echo "[Unit]"
            echo "# Généré par $SCRIPT_NAME : monter les partages NFS avant Docker."
            echo "Wants=network-online.target"
            echo "After=network-online.target"
            local path
            for path in "${docker_mounts[@]}"; do
                printf 'RequiresMountsFor=%s\n' "$path"
            done
        } > "$DOCKER_NFS_DROPIN"
        chmod 644 "$DOCKER_NFS_DROPIN"
    fi

    systemctl daemon-reload
}

state_get_mount() {
    local mountpoint="$1"
    awk -F '\t' -v mp="$mountpoint" '$1 == mp { print $2 "\t" $3 "\t" $4 "\t" $5; exit }' "$NFS_STATE_FILE" 2>/dev/null || true
}

state_remove_mount() {
    local mountpoint="$1"
    local tmp
    tmp="$(mktemp)"
    awk -F '\t' -v mp="$mountpoint" 'BEGIN{OFS="\t"} $1 != mp { print }' "$NFS_STATE_FILE" > "$tmp"
    cat "$tmp" > "$NFS_STATE_FILE"
    rm -f "$tmp"
}

add_nfs_share() {
    local server="$1"
    local export_path="$2"
    local mountpoint="$3"
    local mode="$4"
    local docker_used="$5"
    local source old_state old_source old_docker old_managed old_mode existing_line
    local mount_unit automount_unit tmp

    source="${server}:${export_path}"

    if ! valid_nfs_server "$server"; then
        error "Adresse du serveur invalide. Utilise une IP ou un nom DNS (IPv6 entre crochets)."
        return 1
    fi
    case "$mode" in
        automount|boot) ;;
        *) error "Mode de montage interne invalide : $mode"; return 1 ;;
    esac
    case "$docker_used" in
        yes|no) ;;
        *) error "Choix Docker interne invalide : $docker_used"; return 1 ;;
    esac
    if [[ ! -f /etc/fstab || ! -r /etc/fstab || ! -w /etc/fstab ]]; then
        error "/etc/fstab est absent, illisible ou non modifiable."
        return 1
    fi

    if ! valid_simple_path "$export_path"; then
        error "Chemin exporté invalide. Il doit être absolu et sans espace (ex. /DATAS/Media)."
        return 1
    fi
    if ! valid_simple_path "$mountpoint" || [[ "$mountpoint" == "/" ]]; then
        error "Point de montage invalide. Utilise un chemin absolu différent de /, sans espace (ex. /mnt/Media)."
        return 1
    fi
    mkdir -p "$mountpoint"
    old_state="$(state_get_mount "$mountpoint")"

    if [[ -n "$old_state" ]]; then
        IFS=
        if ! ask_yes_no "Reconfigurer ce montage avec les nouveaux paramètres ?" "n"; then
            info "Ancien montage conservé."
            return 0
        fi

        cp -a /etc/fstab "/etc/fstab.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"
        mount_unit="$(systemd-escape --path --suffix=mount "$mountpoint")"
        automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"
        systemctl stop "$automount_unit" 2>/dev/null || true
        systemctl stop "$mount_unit" 2>/dev/null || true
        tmp="$(mktemp)"
        awk -v src="$old_source" -v mp="$mountpoint" 'BEGIN{removed=0} { if (!removed && $1==src && $2==mp && $3=="nfs") {removed=1; next} print }' /etc/fstab > "$tmp"
        cat "$tmp" > /etc/fstab
        rm -f "$tmp"
        state_remove_mount "$mountpoint"
    else
        existing_line="$(awk -v mp="$mountpoint" 'NF >= 3 && $1 !~ /^#/ && $2==mp {print; exit}' /etc/fstab)"
        if [[ -n "$existing_line" ]]; then
            local existing_source existing_type
            existing_source="$(awk '{print $1}' <<< "$existing_line")"
            existing_type="$(awk '{print $3}' <<< "$existing_line")"
            if [[ "$existing_source" != "$source" || ( "$existing_type" != "nfs" && "$existing_type" != "nfs4" ) ]]; then
                error "Le point $mountpoint est déjà utilisé dans /etc/fstab par une autre entrée : $existing_line"
                return 1
            fi
            info "Le même partage existe déjà dans /etc/fstab ; le script ne modifie pas cette entrée."
            printf '%s\t%s\t%s\tno\t%s\n' "$mountpoint" "$source" "$docker_used" "$mode" >> "$NFS_STATE_FILE"
            refresh_docker_nfs_dependency
            return 0
        fi

        cp -a /etc/fstab "/etc/fstab.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"
    fi

    local options
    if [[ "$mode" == "automount" ]]; then
        options="defaults,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30s"
    else
        options="defaults,_netdev,nofail,x-systemd.mount-timeout=30s"
    fi

    printf '%s\t%s\t%s\tyes\t%s\n' "$mountpoint" "$source" "$docker_used" "$mode" >> "$NFS_STATE_FILE"
    printf '%s %s nfs %s 0 0\n' "$source" "$mountpoint" "$options" >> /etc/fstab

    systemctl daemon-reload
    refresh_docker_nfs_dependency

    mount_unit="$(systemd-escape --path --suffix=mount "$mountpoint")"
    automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"

    if [[ "$mode" == "automount" ]]; then
        if systemctl start "$automount_unit"; then
            success "Automontage NFS activé : $mountpoint sera monté au premier accès."
        else
            warn "L'entrée fstab est créée, mais l'unité $automount_unit n'a pas pu démarrer."
        fi
    else
        info "Tentative de montage immédiat..."
        if timeout 35s mount "$mountpoint"; then
            success "Partage NFS monté sur $mountpoint."
        else
            warn "Le partage n'a pas pu être monté maintenant. L'entrée persistante reste en place pour les prochains démarrages."
        fi
    fi

    if [[ "$docker_used" == "yes" ]]; then
        info "Docker sera configuré pour attendre le montage de $mountpoint avant de démarrer."
        if [[ "$mode" == "automount" ]]; then
            info "Vérification du partage requis par Docker (délai maximal : 35 secondes)..."
            timeout 35s mount "$mountpoint" || warn "Le montage n'est pas accessible actuellement. Le démarrage de Docker dépendra de la disponibilité de ce partage."
        fi
    fi

    success "Configuration NFS enregistrée pour $mountpoint."
}

configure_nfs() {
    echo
    info "Configuration des montages NFS pour $(hostname)."
    apt-get update
    apt-get install -y nfs-common

    local default_server server export_path mountpoint mode_choice mode docker_choice docker_used again
    default_server=""
    [[ -f "$NFS_SERVER_FILE" ]] && default_server="$(cat "$NFS_SERVER_FILE")"

    while true; do
        echo
        if ! read -r -p "Adresse IP/nom DNS du serveur NFS [${default_server:-à saisir}] : " server; then
            break
        fi
        server="${server:-$default_server}"
        if [[ -z "$server" ]]; then
            warn "Adresse du serveur NFS obligatoire."
            continue
        fi
        if ! valid_nfs_server "$server"; then
            warn "Adresse invalide. Utilise une IP ou un nom DNS (IPv6 entre crochets)."
            continue
        fi
        printf '%s\n' "$server" > "$NFS_SERVER_FILE"
        chmod 600 "$NFS_SERVER_FILE"

        if ! read -r -p "Chemin exporté sur l'hôte (ex. /DATAS/Media) : " export_path; then
            break
        fi
        if ! read -r -p "Point de montage local sur cette VM (ex. /mnt/Media) : " mountpoint; then
            break
        fi

        echo
        echo "Mode de montage :"
        echo "  1. Automontage au premier accès (recommandé, évite de bloquer le démarrage)"
        echo "  2. Tentative de montage au démarrage"
        if ! read -r -p "Choix [1] : " mode_choice; then
            break
        fi
        mode_choice="${mode_choice:-1}"
        case "$mode_choice" in
            1) mode="automount" ;;
            2) mode="boot" ;;
            *) warn "Choix invalide ; automontage sélectionné."; mode="automount" ;;
        esac

        if ask_yes_no "Ce partage sera-t-il utilisé par Docker (bind mounts/volumes) ?" "n"; then
            docker_used="yes"
        else
            docker_used="no"
        fi

        if add_nfs_share "$server" "$export_path" "$mountpoint" "$mode" "$docker_used"; then
            :
        else
            warn "Ce partage n'a pas été ajouté. Vérifie les paramètres et le journal avant de continuer."
        fi

        if ! ask_yes_no "Ajouter un autre partage NFS sur cette VM ?" "n"; then
            break
        fi
        default_server="$server"
    done

    refresh_docker_nfs_dependency
    success "Configuration NFS terminée. Les montages enregistrés sont persistants dans /etc/fstab."
}

# -----------------------------------------------------------------------------
# Agent invité QEMU pour les VM hébergées sous Proxmox.
# -----------------------------------------------------------------------------
install_qemu_guest_agent() {
    echo
    info "Installation de QEMU Guest Agent..."
    apt-get update
    apt-get install -y qemu-guest-agent
    systemctl enable qemu-guest-agent
    if systemctl start qemu-guest-agent && systemctl is-active --quiet qemu-guest-agent; then
        success "QEMU Guest Agent est installé et actif."
    else
        warn "Le paquet est installé, mais le service n'est pas actif. Vérifie que le périphérique QEMU Guest Agent est activé dans les paramètres de la VM Proxmox."
    fi
    info "L'option QEMU Guest Agent doit également être activée dans les paramètres de la VM Proxmox."
}

# -----------------------------------------------------------------------------
# Nom d'hôte
# -----------------------------------------------------------------------------
configure_hostname() {
    local current_name new_name
    current_name="$(hostname)"
    echo
    read -r -p "Nouveau nom d'hôte [$current_name] : " new_name || true
    new_name="${new_name:-$current_name}"

    if [[ ! "$new_name" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,62}$ ]]; then
        error "Nom d'hôte invalide. Utilise des lettres, chiffres, points et tirets."
        return 0
    fi

    if [[ "$new_name" == "$current_name" ]]; then
        info "Le nom d'hôte ne change pas."
        return 0
    fi

    hostnamectl set-hostname "$new_name"

    if [[ -f /etc/hosts ]]; then
        cp -a /etc/hosts "/etc/hosts.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"
        if grep -Eq '^[[:space:]]*127\.0\.1\.1[[:space:]]+[^#[:space:]]+' /etc/hosts; then
            sed -i -E "/^[[:space:]]*127\\.0\\.1\\.1[[:space:]]+/ s/^([[:space:]]*127\\.0\\.1\\.1[[:space:]]+)[^#[:space:]]+/\\1${new_name}/" /etc/hosts
        else
            printf '\n127.0.1.1\t%s\n' "$new_name" >> /etc/hosts
        fi
    else
        warn "/etc/hosts est absent ; le nom d'hôte a été changé, mais aucune entrée locale n'a pu être ajoutée."
    fi

    success "Nom d'hôte configuré : $new_name"
}

# -----------------------------------------------------------------------------
# Informations de la machine
# -----------------------------------------------------------------------------
show_system_info() {
    echo
    echo "============== INFORMATIONS VM =============="
    printf 'Nom d’hôte : %s\n' "$(hostname)"
    printf 'Debian     : %s (%s)\n' "$DEBIAN_VERSION" "$DEBIAN_CODENAME"
    printf 'Noyau      : %s\n' "$(uname -r)"
    printf 'Architecture : %s\n' "$(dpkg --print-architecture)"
    echo
    if command -v docker >/dev/null 2>&1; then
        docker --version || true
        systemctl is-active docker 2>/dev/null || true
    else
        echo "Docker : non installé"
    fi
    if command -v docker-compose >/dev/null 2>&1; then
        docker-compose version || true
    elif command -v docker >/dev/null 2>&1; then
        docker compose version 2>/dev/null || true
    fi
    echo
    if [[ -s "$NFS_STATE_FILE" ]]; then
        echo "Montages NFS enregistrés :"
        awk -F '\t' '{printf "- %s <= %s (Docker : %s, mode : %s)\n", $1, $2, $3, $5}' "$NFS_STATE_FILE"
    else
        echo "Montages NFS enregistrés : aucun"
    fi
    echo "============================================="
}

# -----------------------------------------------------------------------------
# Installation complète
# -----------------------------------------------------------------------------
full_setup() {
    echo
    warn "La préparation complète va mettre à niveau Debian et installer les outils sélectionnés."
    if ! ask_yes_no "Continuer ?" "n"; then
        return 0
    fi

    apt_update_upgrade
    install_essential_tools
    configure_automatic_updates

    if ask_yes_no "Installer Docker et Docker Compose depuis APT Debian ?" "o"; then
        install_docker
    fi

    if ask_yes_no "Configurer un ou plusieurs partages NFS pour cette VM ?" "n"; then
        configure_nfs
    fi

    if ask_yes_no "Installer QEMU Guest Agent (VM Proxmox) ?" "n"; then
        install_qemu_guest_agent
    fi

    if ask_yes_no "Modifier le nom d'hôte de cette VM ?" "n"; then
        configure_hostname
    fi

    success "Préparation complète terminée. Vérifie les opérations ci-dessus avant de déployer tes services."
}

# -----------------------------------------------------------------------------
# Menu
# -----------------------------------------------------------------------------
show_menu() {
    clear 2>/dev/null || true
    echo "============================================================"
    echo "             PREPARATION VM - DEBIAN"
    echo "============================================================"
    printf 'Machine : %s | Debian %s (%s)\n' "$(hostname)" "$DEBIAN_VERSION" "$DEBIAN_CODENAME"
    echo "------------------------------------------------------------"
    echo "  1. Mise à jour complète du système"
    echo "  2. Installer les outils essentiels"
    echo "  3. Installer Docker + Compose (APT Debian)"
    echo "  4. Installer Portainer Agent"
    echo "  5. Configurer un ou plusieurs montages NFS"
    echo "  6. Activer les mises à jour automatiques (tous paquets Debian)"
    echo "  7. Installer QEMU Guest Agent (Proxmox)"
    echo "  8. Modifier le nom d'hôte de la VM"
    echo "  9. Informations système et montages"
    echo " 10. Préparation complète"
    echo "  0. Quitter"
    echo "============================================================"
}

main() {
    echo
    info "$SCRIPT_NAME démarré en root sur $PRETTY_NAME."
    ensure_sudo_user

    while true; do
        show_menu
        local choice
        read -r -p "Choisis une option : " choice || choice="0"
        case "$choice" in
            1) apt_update_upgrade; pause ;;
            2) install_essential_tools; pause ;;
            3) install_docker; pause ;;
            4) install_portainer_agent; pause ;;
            5) configure_nfs; pause ;;
            6) configure_automatic_updates; pause ;;
            7) install_qemu_guest_agent; pause ;;
            8) configure_hostname; pause ;;
            9) show_system_info; pause ;;
            10) full_setup; pause ;;
            0) echo "Fin du script."; exit 0 ;;
            *) warn "Option inconnue."; pause ;;
        esac
    done
}

main
\t' read -r old_source old_docker old_managed old_mode <<< "$old_state"

        local matching_lines
        if [[ "$old_managed" == "yes" ]]; then
            matching_lines="$(awk -v src="$old_source" -v mp="$mountpoint" 'NF >= 3 && $1 !~ /^#/ && $1 == src && $2 == mp && $3 == "nfs" { count++ } END { print count + 0 }' /etc/fstab)"
        else
            matching_lines="$(awk -v src="$old_source" -v mp="$mountpoint" 'NF >= 3 && $1 !~ /^#/ && $1 == src && $2 == mp && ($3 == "nfs" || $3 == "nfs4") { count++ } END { print count + 0 }' /etc/fstab)"
        fi
        if [[ "$matching_lines" -ne 1 ]]; then
            error "L'état NFS du script ne correspond plus à une entrée unique dans /etc/fstab. Vérifie le fichier avant de continuer."
            return 1
        fi

        if [[ "$old_source" == "$source" && "$old_docker" == "$docker_used" && "$old_mode" == "$mode" ]]; then
            refresh_docker_nfs_dependency
            if [[ "$old_managed" == "yes" && "$mode" == "automount" ]]; then
                local automount_unit
                automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"
                systemctl start "$automount_unit"
            fi
            success "Ce partage NFS est déjà enregistré avec les mêmes paramètres pour $mountpoint."
            return 0
        fi

        if [[ "$old_managed" != "yes" ]]; then
            if [[ "$old_source" == "$source" && "$old_mode" == "$mode" ]]; then
                tmp="$(mktemp)"
                awk -F '\t' -v mp="$mountpoint" -v docker="$docker_used" 'BEGIN{OFS="\t"} $1 == mp {$3=docker} {print}' "$NFS_STATE_FILE" > "$tmp"
                cat "$tmp" > "$NFS_STATE_FILE"
                rm -f "$tmp"
                refresh_docker_nfs_dependency
                success "Le partage NFS existant est conservé ; son utilisation par Docker a été mise à jour."
                return 0
            fi
            error "Le point $mountpoint correspond à une entrée fstab que le script ne gère pas. La source et le mode de montage doivent être modifiés manuellement."
            return 1
        fi

        warn "Un partage géré par ce script existe déjà sur $mountpoint : $old_source"
        if ! ask_yes_no "Reconfigurer ce montage avec les nouveaux paramètres ?" "n"; then
            info "Ancien montage conservé."
            return 0
        fi

        cp -a /etc/fstab "/etc/fstab.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"
        mount_unit="$(systemd-escape --path --suffix=mount "$mountpoint")"
        automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"
        systemctl stop "$automount_unit" 2>/dev/null || true
        systemctl stop "$mount_unit" 2>/dev/null || true
        tmp="$(mktemp)"
        awk -v src="$old_source" -v mp="$mountpoint" 'BEGIN{removed=0} { if (!removed && $1==src && $2==mp && $3=="nfs") {removed=1; next} print }' /etc/fstab > "$tmp"
        cat "$tmp" > /etc/fstab
        rm -f "$tmp"
        state_remove_mount "$mountpoint"
    else
        existing_line="$(awk -v mp="$mountpoint" 'NF >= 3 && $1 !~ /^#/ && $2==mp {print; exit}' /etc/fstab)"
        if [[ -n "$existing_line" ]]; then
            local existing_source existing_type
            existing_source="$(awk '{print $1}' <<< "$existing_line")"
            existing_type="$(awk '{print $3}' <<< "$existing_line")"
            if [[ "$existing_source" != "$source" || "$existing_type" != "nfs" ]]; then
                error "Le point $mountpoint est déjà utilisé dans /etc/fstab par une autre entrée : $existing_line"
                return 1
            fi
            info "Le même partage existe déjà dans /etc/fstab ; le script ne modifie pas cette entrée."
            printf '%s\t%s\t%s\tno\t%s\n' "$mountpoint" "$source" "$docker_used" "$mode" >> "$NFS_STATE_FILE"
            refresh_docker_nfs_dependency
            return 0
        fi

        cp -a /etc/fstab "/etc/fstab.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"
    fi

    local options
    if [[ "$mode" == "automount" ]]; then
        options="defaults,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30s"
    else
        options="defaults,_netdev,nofail,x-systemd.mount-timeout=30s"
    fi

    printf '%s\t%s\t%s\tyes\t%s\n' "$mountpoint" "$source" "$docker_used" "$mode" >> "$NFS_STATE_FILE"
    printf '%s %s nfs %s 0 0\n' "$source" "$mountpoint" "$options" >> /etc/fstab

    systemctl daemon-reload
    refresh_docker_nfs_dependency

    mount_unit="$(systemd-escape --path --suffix=mount "$mountpoint")"
    automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"

    if [[ "$mode" == "automount" ]]; then
        if systemctl start "$automount_unit"; then
            success "Automontage NFS activé : $mountpoint sera monté au premier accès."
        else
            warn "L'entrée fstab est créée, mais l'unité $automount_unit n'a pas pu démarrer."
        fi
    else
        info "Tentative de montage immédiat..."
        if timeout 35s mount "$mountpoint"; then
            success "Partage NFS monté sur $mountpoint."
        else
            warn "Le partage n'a pas pu être monté maintenant. L'entrée persistante reste en place pour les prochains démarrages."
        fi
    fi

    if [[ "$docker_used" == "yes" ]]; then
        info "Docker sera configuré pour attendre le montage de $mountpoint avant de démarrer."
        if [[ "$mode" == "automount" ]]; then
            info "Vérification du partage requis par Docker (délai maximal : 35 secondes)..."
            timeout 35s mount "$mountpoint" || warn "Le montage n'est pas accessible actuellement. Le démarrage de Docker dépendra de la disponibilité de ce partage."
        fi
    fi

    success "Configuration NFS enregistrée pour $mountpoint."
}

configure_nfs() {
    echo
    info "Configuration des montages NFS pour $(hostname)."
    apt-get update
    apt-get install -y nfs-common

    local default_server server export_path mountpoint mode_choice mode docker_choice docker_used again
    default_server=""
    [[ -f "$NFS_SERVER_FILE" ]] && default_server="$(cat "$NFS_SERVER_FILE")"

    while true; do
        echo
        if ! read -r -p "Adresse IP/nom DNS du serveur NFS [${default_server:-à saisir}] : " server; then
            break
        fi
        server="${server:-$default_server}"
        if [[ -z "$server" ]]; then
            warn "Adresse du serveur NFS obligatoire."
            continue
        fi
        if ! valid_nfs_server "$server"; then
            warn "Adresse invalide. Utilise une IP ou un nom DNS (IPv6 entre crochets)."
            continue
        fi
        printf '%s\n' "$server" > "$NFS_SERVER_FILE"
        chmod 600 "$NFS_SERVER_FILE"

        if ! read -r -p "Chemin exporté sur l'hôte (ex. /DATAS/Media) : " export_path; then
            break
        fi
        if ! read -r -p "Point de montage local sur cette VM (ex. /mnt/Media) : " mountpoint; then
            break
        fi

        echo
        echo "Mode de montage :"
        echo "  1. Automontage au premier accès (recommandé, évite de bloquer le démarrage)"
        echo "  2. Tentative de montage au démarrage"
        if ! read -r -p "Choix [1] : " mode_choice; then
            break
        fi
        mode_choice="${mode_choice:-1}"
        case "$mode_choice" in
            1) mode="automount" ;;
            2) mode="boot" ;;
            *) warn "Choix invalide ; automontage sélectionné."; mode="automount" ;;
        esac

        if ask_yes_no "Ce partage sera-t-il utilisé par Docker (bind mounts/volumes) ?" "n"; then
            docker_used="yes"
        else
            docker_used="no"
        fi

        if add_nfs_share "$server" "$export_path" "$mountpoint" "$mode" "$docker_used"; then
            :
        else
            warn "Ce partage n'a pas été ajouté. Vérifie les paramètres et le journal avant de continuer."
        fi

        if ! ask_yes_no "Ajouter un autre partage NFS sur cette VM ?" "n"; then
            break
        fi
        default_server="$server"
    done

    refresh_docker_nfs_dependency
    success "Configuration NFS terminée. Les montages enregistrés sont persistants dans /etc/fstab."
}

# -----------------------------------------------------------------------------
# Agent invité QEMU pour les VM hébergées sous Proxmox.
# -----------------------------------------------------------------------------
install_qemu_guest_agent() {
    echo
    info "Installation de QEMU Guest Agent..."
    apt-get update
    apt-get install -y qemu-guest-agent
    systemctl enable qemu-guest-agent
    if systemctl start qemu-guest-agent && systemctl is-active --quiet qemu-guest-agent; then
        success "QEMU Guest Agent est installé et actif."
    else
        warn "Le paquet est installé, mais le service n'est pas actif. Vérifie que le périphérique QEMU Guest Agent est activé dans les paramètres de la VM Proxmox."
    fi
    info "L'option QEMU Guest Agent doit également être activée dans les paramètres de la VM Proxmox."
}

# -----------------------------------------------------------------------------
# Nom d'hôte
# -----------------------------------------------------------------------------
configure_hostname() {
    local current_name new_name
    current_name="$(hostname)"
    echo
    read -r -p "Nouveau nom d'hôte [$current_name] : " new_name || true
    new_name="${new_name:-$current_name}"

    if [[ ! "$new_name" =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,62}$ ]]; then
        error "Nom d'hôte invalide. Utilise des lettres, chiffres, points et tirets."
        return 0
    fi

    if [[ "$new_name" == "$current_name" ]]; then
        info "Le nom d'hôte ne change pas."
        return 0
    fi

    hostnamectl set-hostname "$new_name"

    if [[ -f /etc/hosts ]]; then
        cp -a /etc/hosts "/etc/hosts.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"
        if grep -Eq '^[[:space:]]*127\.0\.1\.1[[:space:]]+[^#[:space:]]+' /etc/hosts; then
            sed -i -E "/^[[:space:]]*127\\.0\\.1\\.1[[:space:]]+/ s/^([[:space:]]*127\\.0\\.1\\.1[[:space:]]+)[^#[:space:]]+/\\1${new_name}/" /etc/hosts
        else
            printf '\n127.0.1.1\t%s\n' "$new_name" >> /etc/hosts
        fi
    else
        warn "/etc/hosts est absent ; le nom d'hôte a été changé, mais aucune entrée locale n'a pu être ajoutée."
    fi

    success "Nom d'hôte configuré : $new_name"
}

# -----------------------------------------------------------------------------
# Informations de la machine
# -----------------------------------------------------------------------------
show_system_info() {
    echo
    echo "============== INFORMATIONS VM =============="
    printf 'Nom d’hôte : %s\n' "$(hostname)"
    printf 'Debian     : %s (%s)\n' "$DEBIAN_VERSION" "$DEBIAN_CODENAME"
    printf 'Noyau      : %s\n' "$(uname -r)"
    printf 'Architecture : %s\n' "$(dpkg --print-architecture)"
    echo
    if command -v docker >/dev/null 2>&1; then
        docker --version || true
        systemctl is-active docker 2>/dev/null || true
    else
        echo "Docker : non installé"
    fi
    if command -v docker-compose >/dev/null 2>&1; then
        docker-compose version || true
    elif command -v docker >/dev/null 2>&1; then
        docker compose version 2>/dev/null || true
    fi
    echo
    if [[ -s "$NFS_STATE_FILE" ]]; then
        echo "Montages NFS enregistrés :"
        awk -F '\t' '{printf "- %s <= %s (Docker : %s, mode : %s)\n", $1, $2, $3, $5}' "$NFS_STATE_FILE"
    else
        echo "Montages NFS enregistrés : aucun"
    fi
    echo "============================================="
}

# -----------------------------------------------------------------------------
# Installation complète
# -----------------------------------------------------------------------------
full_setup() {
    echo
    warn "La préparation complète va mettre à niveau Debian et installer les outils sélectionnés."
    if ! ask_yes_no "Continuer ?" "n"; then
        return 0
    fi

    apt_update_upgrade
    install_essential_tools
    configure_automatic_updates

    if ask_yes_no "Installer Docker et Docker Compose depuis APT Debian ?" "o"; then
        install_docker
    fi

    if ask_yes_no "Configurer un ou plusieurs partages NFS pour cette VM ?" "n"; then
        configure_nfs
    fi

    if ask_yes_no "Installer QEMU Guest Agent (VM Proxmox) ?" "n"; then
        install_qemu_guest_agent
    fi

    if ask_yes_no "Modifier le nom d'hôte de cette VM ?" "n"; then
        configure_hostname
    fi

    success "Préparation complète terminée. Vérifie les opérations ci-dessus avant de déployer tes services."
}

# -----------------------------------------------------------------------------
# Menu
# -----------------------------------------------------------------------------
show_menu() {
    clear 2>/dev/null || true
    echo "============================================================"
    echo "             PREPARATION VM - DEBIAN"
    echo "============================================================"
    printf 'Machine : %s | Debian %s (%s)\n' "$(hostname)" "$DEBIAN_VERSION" "$DEBIAN_CODENAME"
    echo "------------------------------------------------------------"
    echo "  1. Mise à jour complète du système"
    echo "  2. Installer les outils essentiels"
    echo "  3. Installer Docker + Compose (APT Debian)"
    echo "  4. Installer Portainer Agent"
    echo "  5. Configurer un ou plusieurs montages NFS"
    echo "  6. Activer les mises à jour automatiques (tous paquets Debian)"
    echo "  7. Installer QEMU Guest Agent (Proxmox)"
    echo "  8. Modifier le nom d'hôte de la VM"
    echo "  9. Informations système et montages"
    echo " 10. Préparation complète"
    echo "  0. Quitter"
    echo "============================================================"
}

main() {
    echo
    info "$SCRIPT_NAME démarré en root sur $PRETTY_NAME."
    ensure_sudo_user

    while true; do
        show_menu
        local choice
        read -r -p "Choisis une option : " choice || choice="0"
        case "$choice" in
            1) apt_update_upgrade; pause ;;
            2) install_essential_tools; pause ;;
            3) install_docker; pause ;;
            4) install_portainer_agent; pause ;;
            5) configure_nfs; pause ;;
            6) configure_automatic_updates; pause ;;
            7) install_qemu_guest_agent; pause ;;
            8) configure_hostname; pause ;;
            9) show_system_info; pause ;;
            10) full_setup; pause ;;
            0) echo "Fin du script."; exit 0 ;;
            *) warn "Option inconnue."; pause ;;
        esac
    done
}

main
