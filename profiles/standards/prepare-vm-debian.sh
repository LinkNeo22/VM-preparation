#!/usr/bin/env bash
# prepare-vm-debian.sh
# Prépare une VM Debian destinée à héberger des services/containers.
# Debian 12 (Bookworm) et Debian 13 (Trixie).

set -Eeuo pipefail

SCRIPT_NAME="prepare-vm-debian.sh"
SCRIPT_VERSION="2.1.0"
CHECK_ONLY=0
PROFILE_BOOTSTRAP=0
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

usage() {
    cat <<EOF_USAGE
${SCRIPT_NAME} v${SCRIPT_VERSION}

Usage :
  ./${SCRIPT_NAME}           Ouvre le menu interactif
  ./${SCRIPT_NAME} --check   Effectue un diagnostic sans modifier la VM
  ./${SCRIPT_NAME} --profile-bootstrap Prépare le socle commun pour un profil spécialisé
  ./${SCRIPT_NAME} --help    Affiche cette aide
  ./${SCRIPT_NAME} --version Affiche la version
EOF_USAGE
}

for argument in "$@"; do
    case "$argument" in
        --check) CHECK_ONLY=1 ;;
        --profile-bootstrap) PROFILE_BOOTSTRAP=1 ;;
        --help|-h) usage; exit 0 ;;
        --version|-V) printf '%s %s\n' "$SCRIPT_NAME" "$SCRIPT_VERSION"; exit 0 ;;
        *)
            error "Option inconnue : $argument"
            usage >&2
            exit 2
            ;;
    esac
done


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

if [[ "$CHECK_ONLY" -eq 0 ]]; then
    become_root "$@"

    # Empêche deux exécutions concurrentes de modifier APT/fstab simultanément.
    if command -v flock >/dev/null 2>&1; then
        exec 9>/run/lock/prepare-vm-debian.lock
        if ! flock -n 9; then
            error "Une autre instance de $SCRIPT_NAME est déjà en cours."
            exit 1
        fi
    else
        warn "flock est indisponible : aucune protection contre les exécutions simultanées."
    fi

    # Le journal est créé après l'élévation en root.
    umask 077
    mkdir -p /var/log
    touch "$LOG_FILE"
    chmod 600 "$LOG_FILE"
    exec > >(tee -a "$LOG_FILE") 2>&1
else
    info "Mode diagnostic : aucune modification ne sera effectuée."
fi

on_error() {
    local exit_code=$?
    local error_line="${BASH_LINENO[0]:-$LINENO}"
    if [[ "$CHECK_ONLY" -eq 0 ]]; then
        error "Une commande a échoué (code ${exit_code}, ligne ${error_line}). Consulte ${LOG_FILE}."
    else
        error "Une commande de diagnostic a échoué (code ${exit_code}, ligne ${error_line})."
    fi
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
    12|13) ;;
    *)
        error "Versions prises en charge : Debian 12 et Debian 13. Version détectée : $DEBIAN_VERSION"
        exit 1
        ;;
esac

if [[ "$CHECK_ONLY" -eq 0 ]]; then
    mkdir -p "$CONFIG_DIR"
    touch "$NFS_STATE_FILE"
    chmod 700 "$CONFIG_DIR"
    chmod 600 "$NFS_STATE_FILE"
fi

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

    # Les fichiers sont dédiés au script : les réglages globaux Debian restent intacts.
    for config_file in \
        /etc/apt/apt.conf.d/52prepare-vm-unattended-upgrades \
        /etc/apt/apt.conf.d/99prepare-vm-periodic; do
        if [[ -f "$config_file" && ! -f "${config_file}.prepare-vm.bak" ]]; then
            cp -a "$config_file" "${config_file}.prepare-vm.bak"
        fi
    done

    cat > /etc/apt/apt.conf.d/52prepare-vm-unattended-upgrades <<EOF_UPGRADES
// Configuration créée par $SCRIPT_NAME
// Mises à jour de la version Debian installée : base, updates et sécurité.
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

    cat > /etc/apt/apt.conf.d/99prepare-vm-periodic <<'EOF_PERIODIC'
# Configuration créée par prepare-vm-debian.sh.
# Fichier dédié : ne remplace pas /etc/apt/apt.conf.d/20auto-upgrades.
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF_PERIODIC

    chmod 644 \
        /etc/apt/apt.conf.d/52prepare-vm-unattended-upgrades \
        /etc/apt/apt.conf.d/99prepare-vm-periodic

    systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
    success "Mises à jour automatiques activées pour les dépôts Debian configurés."
    info "Les paramètres globaux 20auto-upgrades ont été conservés."
    info "Aucun redémarrage automatique n'est autorisé. Consulte /var/log/unattended-upgrades/ pour les journaux."
}

# -----------------------------------------------------------------------------
# Docker depuis les dépôts officiels Debian (APT), sans ajouter le dépôt Docker.
# Le paquet docker-buildx est ajouté uniquement s'il existe pour cette version.
# -----------------------------------------------------------------------------
package_installed() {
    local package="$1"
    dpkg-query -W -f='${db:Status-Status}' "$package" 2>/dev/null | grep -qx 'installed'
}

docker_start_and_verify() {
    if ! command -v docker >/dev/null 2>&1; then
        error "La commande docker est introuvable après l'installation."
        return 1
    fi

    if ! systemctl enable --now docker || ! systemctl is-active --quiet docker; then
        error "Impossible d'activer ou de démarrer le service Docker."
        return 1
    fi

    success "Docker est installé et son service est actif."
    docker --version

    if docker compose version >/dev/null 2>&1; then
        docker compose version
    elif command -v docker-compose >/dev/null 2>&1; then
        docker-compose version
    else
        warn "Docker fonctionne, mais aucune commande Compose n'a été détectée."
    fi
}

ensure_docker_compose_plugin() {
    local compose_version asset_arch expected url temporary_dir plugin_dir
    if compose_version="$(docker compose version --short 2>/dev/null)" &&
       [[ "$compose_version" =~ ^v?([2-9]|[1-9][0-9])[.][0-9] ]]; then
        info "Docker Compose CLI plugin déjà disponible : $compose_version."
        return 0
    fi

    case "$(dpkg --print-architecture)" in
        amd64)
            asset_arch="x86_64"
            expected="cf2713394ca63900da5d00e0be12045634cea93a504e1ab2f2ae24eed7f2d359"
            ;;
        arm64)
            asset_arch="aarch64"
            expected="e169103deb35aa6633a78eca0a2a0658275d573dd689a33c839c71badfa00cce"
            ;;
        *)
            error "Docker Compose plugin épinglé non pris en charge pour cette architecture."
            return 1
            ;;
    esac

    command -v curl >/dev/null 2>&1 || apt-get install -y curl ca-certificates
    temporary_dir="$(mktemp -d)"
    url="https://github.com/docker/compose/releases/download/v5.8.1/docker-compose-linux-${asset_arch}"
    if ! curl -fsSL --retry 3 "$url" -o "$temporary_dir/docker-compose"; then
        rm -rf "$temporary_dir"
        error "Téléchargement de Docker Compose plugin v5.8.1 impossible."
        return 1
    fi

    if ! printf '%s  %s\n' "$expected" "$temporary_dir/docker-compose" | sha256sum -c -; then
        rm -rf "$temporary_dir"
        error "La vérification SHA-256 de Docker Compose plugin a échoué."
        return 1
    fi

    plugin_dir="/usr/local/lib/docker/cli-plugins"
    install -d -m 0755 "$plugin_dir"
    install -m 0755 "$temporary_dir/docker-compose" "$plugin_dir/docker-compose"
    rm -rf "$temporary_dir"

    docker compose version --short >/dev/null 2>&1 || {
        error "Docker Compose plugin n'est pas opérationnel après installation."
        return 1
    }
    success "Docker Compose plugin installé et vérifié."
}

install_docker_debian() {
    info "Installation de Docker depuis les dépôts Debian..."
    apt-get update

    if package_installed docker-ce; then
        error "Docker CE est déjà installé. Ne mélange pas le dépôt Docker avec les paquets Debian."
        return 1
    fi
    if ! package_available docker.io; then
        error "Le paquet obligatoire docker.io est introuvable dans les dépôts APT configurés."
        return 1
    fi

    local -a docker_packages=(docker.io)
    if package_available docker-buildx; then
        docker_packages+=(docker-buildx)
    else
        warn "docker-buildx est indisponible dans les dépôts Debian configurés."
    fi

    apt-get install -y "${docker_packages[@]}"
    docker_start_and_verify
    ensure_docker_compose_plugin
}

backup_config_file() {
    local file="$1"
    if [[ -e "$file" ]]; then
        cp -a "$file" "${file}.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"
    fi
}

install_docker_official() {
    local architecture keyring sources_file temporary_key
    local remove_conflicts=0 package
    local -a conflicting_packages=()
    architecture="$(dpkg --print-architecture)"
    keyring="/etc/apt/keyrings/docker.asc"
    sources_file="/etc/apt/sources.list.d/docker.sources"

    case "$architecture" in
        amd64|armhf|arm64|ppc64el|s390x) ;;
        *)
            error "Architecture non prise en charge par le dépôt Docker officiel : $architecture"
            return 1
            ;;
    esac

    info "Préparation du dépôt APT officiel Docker pour Debian ${DEBIAN_CODENAME} (${architecture})."
    apt-get update
    apt-get install -y ca-certificates curl

    # Détecte les paquets en conflit, mais ne les retire qu'après avoir
    # confirmé que le dépôt Docker répond et fournit tous les paquets requis.
    for package in docker.io docker-compose docker-doc docker-buildx podman-docker containerd runc; do
        if package_installed "$package"; then
            conflicting_packages+=("$package")
        fi
    done

    if ((${#conflicting_packages[@]} > 0)); then
        warn "Paquets en conflit détectés : ${conflicting_packages[*]}"
        remove_conflicts=1
    fi

    # Simule la transaction APT et présente les suppressions avant toute modification.
    if [[ "$remove_conflicts" -eq 1 ]]; then
        local removal_plan
        if ! removal_plan="$(apt-get -s remove "${conflicting_packages[@]}")"; then
            error "Impossible de simuler le retrait des paquets incompatibles ; aucun paquet n'a été supprimé."
            return 1
        fi
        echo
        warn "Plan APT simulé (lignes de suppression/installation) :"
        printf '%s\n' "$removal_plan" | awk '/^(Remv|Inst|Conf) / {print}'
        warn "Le remplacement peut interrompre les conteneurs pendant le changement de moteur."
        warn "Les données /var/lib/docker ne sont pas supprimées par ce script."
        if ! ask_yes_no "Confirmer cette transaction APT et installer Docker CE ?" "n"; then
            info "Installation Docker officielle annulée ; aucun paquet en conflit n'a été retiré."
            return 0
        fi
    fi

    install -d -m 0755 /etc/apt/keyrings
    temporary_key="$(mktemp)"
    if ! curl -fsSL --retry 3 --connect-timeout 15 --max-time 120 \
        https://download.docker.com/linux/debian/gpg -o "$temporary_key"; then
        rm -f "$temporary_key"
        error "Impossible de télécharger la clé GPG du dépôt Docker."
        return 1
    fi

    backup_config_file "$keyring"
    install -m 0644 "$temporary_key" "$keyring"
    rm -f "$temporary_key"

    backup_config_file "$sources_file"
    cat > "${sources_file}.prepare-vm.tmp" <<EOF_DOCKER_SOURCE
Types: deb
URIs: https://download.docker.com/linux/debian
Suites: ${DEBIAN_CODENAME}
Components: stable
Architectures: ${architecture}
Signed-By: ${keyring}
EOF_DOCKER_SOURCE
    install -m 0644 "${sources_file}.prepare-vm.tmp" "$sources_file"
    rm -f "${sources_file}.prepare-vm.tmp"

    apt-get update

    local -a required_packages=(
        docker-ce docker-ce-cli containerd.io
        docker-buildx-plugin docker-compose-plugin
    )
    for package in "${required_packages[@]}"; do
        if ! package_available "$package"; then
            error "Paquet requis absent du dépôt Docker : $package"
            return 1
        fi
    done

    # Les paquets requis sont désormais disponibles ; l'ancienne pile peut être retirée.
    if [[ "$remove_conflicts" -eq 1 ]]; then
        apt-get remove -y "${conflicting_packages[@]}"
    fi

    apt-get install -y "${required_packages[@]}"
    docker_start_and_verify

    if ! docker compose version >/dev/null 2>&1; then
        error "Le moteur Docker fonctionne, mais le plugin Docker Compose V2 n'est pas disponible."
        return 1
    fi
    if ! docker buildx version >/dev/null 2>&1; then
        warn "Le plugin Buildx n'a pas répondu après son installation."
    fi
}
install_docker() {
    echo
    echo "Source d'installation de Docker :"
    echo "  1. Dépôts Debian (choix conservateur, versions maintenues par Debian)"
    echo "  2. Dépôt officiel Docker (Docker CE + Compose V2 + Buildx)"
    local source_choice
    if ! read -r -p "Choix [1] : " source_choice; then
        return 0
    fi
    source_choice="${source_choice:-1}"

    case "$source_choice" in
        1) install_docker_debian ;;
        2) install_docker_official ;;
        *) warn "Choix invalide ; aucune installation Docker effectuée."; return 1 ;;
    esac

    if command -v docker >/dev/null 2>&1 && systemctl is-active --quiet docker; then
        if ask_yes_no "Souhaites-tu installer Portainer Agent sur cette VM maintenant ?" "n"; then
            install_portainer_agent
        fi
    fi
}

install_portainer_agent() {
    echo
    if ! command -v docker >/dev/null 2>&1 || ! systemctl is-active --quiet docker; then
        warn "Docker n'est pas installé ou son service n'est pas actif. Installe Docker avant Portainer Agent."
        return 0
    fi

    local agent_version existing_state agent_bind_address agent_secret
    read -r -p "Version exacte de ton Portainer Server (ex. 2.x.y ou lts) : " agent_version || true
    if [[ -z "$agent_version" ]]; then
        warn "Aucune version saisie ; installation de Portainer Agent annulée."
        return 0
    fi
    if [[ ! "$agent_version" =~ ^[A-Za-z0-9._-]+$ ]]; then
        error "Format de version invalide. Exemple attendu : 2.x.y"
        return 1
    fi

    if ! command -v ip >/dev/null 2>&1; then
        error "La commande ip est absente ; installe iproute2 avant Portainer Agent."
        return 1
    fi

    local detected_bind_address requested_bind_address
    detected_bind_address="$(ip -o -4 route get 1.1.1.1 2>/dev/null | awk '{for (i=1; i<=NF; i++) if ($i == "src") {print $(i+1); exit}}' || true)"
    while true; do
        if [[ -n "$detected_bind_address" ]]; then
            read -r -p "Adresse IPv4 d'écoute de l'Agent [${detected_bind_address}] (0.0.0.0 = toutes) : " requested_bind_address || return 1
            agent_bind_address="${requested_bind_address:-$detected_bind_address}"
        else
            warn "Aucune adresse IPv4 de route par défaut n'a été détectée."
            read -r -p "Saisis une adresse IPv4 locale pour Portainer Agent (0.0.0.0 = toutes) : " agent_bind_address || return 1
            if [[ -z "$agent_bind_address" ]]; then
                warn "Une adresse est nécessaire ; aucune écoute n'a été configurée."
                continue
            fi
        fi

        if [[ "$agent_bind_address" == "0.0.0.0" ]]; then
            warn "0.0.0.0 publie le port 9001 sur toutes les interfaces réseau."
            if ask_yes_no "Confirmer explicitement l'écoute sur toutes les interfaces ?" "n"; then
                break
            fi
            detected_bind_address=""
            continue
        fi

        if ip -o -4 addr show | awk '{sub(/\/.*/, "", $4); print $4}' | grep -Fxq "$agent_bind_address"; then
            break
        fi
        warn "L'adresse $agent_bind_address n'est pas configurée sur cette VM. Essaie une IP LAN ou Tailscale locale."
        detected_bind_address=""
    done

    agent_secret=""
    if ask_yes_no "Le Portainer Server utilise-t-il AGENT_SECRET ?" "n"; then
        read -r -s -p "Saisis le même AGENT_SECRET que sur Portainer Server : " agent_secret || true
        printf '\n'
        if [[ -z "$agent_secret" ]]; then
            error "Le secret ne peut pas être vide."
            return 1
        fi
    fi

    info "Téléchargement de portainer/agent:$agent_version avant tout remplacement éventuel."
    docker pull "portainer/agent:$agent_version"

    existing_state="$(docker container inspect -f '{{.State.Status}}' portainer_agent 2>/dev/null || true)"
    if [[ -n "$existing_state" ]]; then
        warn "Un conteneur nommé portainer_agent existe déjà (état : $existing_state)."
        if ! ask_yes_no "Le supprimer et le recréer avec la configuration demandée ?" "n"; then
            unset agent_secret
            info "Conteneur Portainer Agent existant conservé."
            return 0
        fi
        docker rm -f portainer_agent
    fi

    local -a agent_args=(
        run -d
        --name portainer_agent
        --restart=always
        -p "${agent_bind_address}:9001:9001"
        -v /var/run/docker.sock:/var/run/docker.sock
        -v /var/lib/docker/volumes:/var/lib/docker/volumes
        -v /:/host
    )
    if [[ -n "$agent_secret" ]]; then
        agent_args+=(-e "AGENT_SECRET=$agent_secret")
    fi

    docker "${agent_args[@]}" "portainer/agent:$agent_version"
    unset agent_secret

    if ! docker container inspect -f '{{.State.Running}}' portainer_agent 2>/dev/null | grep -qx true; then
        error "Le conteneur Portainer Agent a été créé, mais il n'est pas en cours d'exécution."
        return 1
    fi

    success "Portainer Agent est démarré sur ${agent_bind_address}:9001."
    if [[ "$agent_bind_address" == "0.0.0.0" ]]; then
        warn "Le port 9001 écoute sur toutes les interfaces. Ne l'expose jamais directement sur Internet."
    else
        info "L'Agent n'écoute que sur l'adresse $agent_bind_address."
    fi
    info "Si AGENT_SECRET est activé sur Portainer Server, la même valeur doit être configurée sur cet Agent."
    warn "Si le serveur ne peut pas joindre le port 9001 (NAT ou filtrage), étudie Portainer Edge Agent : il ne nécessite pas de port entrant sur la VM."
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

restore_previous_nfs_mount() {
    local mountpoint="$1"
    local mode="$2"
    local automount_unit
    automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"

    systemctl daemon-reload || true
    if [[ "$mode" == "automount" ]]; then
        if ! systemctl start "$automount_unit"; then
            warn "L'ancienne configuration est restaurée, mais l'automontage $automount_unit n'a pas pu être réactivé."
        fi
    elif [[ "$mode" == "boot" ]]; then
        timeout 35s mount "$mountpoint" || warn "L'ancienne configuration est restaurée, mais le partage $mountpoint n'a pas pu être remonté immédiatement."
    fi
}

write_nfs_state_entry() {
    local mountpoint="$1"
    local source="$2"
    local docker_used="$3"
    local managed="$4"
    local mode="$5"
    local state_tmp state_backup

    state_tmp="$(mktemp "${NFS_STATE_FILE}.XXXXXX")"
    state_backup="$(mktemp "${NFS_STATE_FILE}.backup.XXXXXX")"
    if ! cp -a "$NFS_STATE_FILE" "$state_backup"; then
        rm -f "$state_tmp" "$state_backup"
        error "Impossible de sauvegarder l'état NFS."
        return 1
    fi
    if ! awk -F '\t' -v mp="$mountpoint" '$1 != mp {print}' "$NFS_STATE_FILE" > "$state_tmp"; then
        rm -f "$state_tmp" "$state_backup"
        error "Impossible de préparer l'état NFS."
        return 1
    fi

    printf '%s\t%s\t%s\t%s\t%s\n' "$mountpoint" "$source" "$docker_used" "$managed" "$mode" >> "$state_tmp"
    chmod --reference="$NFS_STATE_FILE" "$state_tmp"

    if ! mv -f "$state_tmp" "$NFS_STATE_FILE"; then
        rm -f "$state_tmp" "$state_backup"
        error "Impossible d'enregistrer l'état NFS."
        return 1
    fi
    if ! refresh_docker_nfs_dependency; then
        cp -a "$state_backup" "$NFS_STATE_FILE"
        refresh_docker_nfs_dependency || true
        rm -f "$state_backup"
        error "Impossible de recharger systemd ; l'ancien état NFS a été restauré."
        return 1
    fi

    rm -f "$state_backup"
}

state_get_mount() {
    local mountpoint="$1"
    awk -F '\t' -v mp="$mountpoint" '$1 == mp { print $2 "\t" $3 "\t" $4 "\t" $5; exit }' "$NFS_STATE_FILE" 2>/dev/null || true
}

add_nfs_share() {
    local server="$1"
    local export_path="$2"
    local mountpoint="$3"
    local mode="$4"
    local docker_used="$5"
    local source old_state old_source old_docker old_managed old_mode existing_line
    local mount_unit automount_unit tmp fstab_tmp state_tmp state_backup fstab_backup
    local replace_existing=0 mounted_source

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
    if [[ -d "$mountpoint" ]] && ! mountpoint -q "$mountpoint"; then
        local existing_content
        existing_content="$(find "$mountpoint" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null || true)"
        if [[ -n "$existing_content" ]]; then
            warn "Le répertoire $mountpoint contient déjà des fichiers. Le montage NFS les masquera tant qu'il sera actif."
            if ! ask_yes_no "Continuer malgré la présence de données locales dans $mountpoint ?" "n"; then
                return 1
            fi
        fi
    fi

    mkdir -p "$mountpoint"
    old_state="$(state_get_mount "$mountpoint")"

    if [[ -n "$old_state" ]]; then
        IFS=$'\t' read -r old_source old_docker old_managed old_mode <<< "$old_state"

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
                local existing_automount_unit
                existing_automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"
                systemctl start "$existing_automount_unit"
            fi
            success "Ce partage NFS est déjà enregistré avec les mêmes paramètres pour $mountpoint."
            return 0
        fi

        if [[ "$old_managed" != "yes" ]]; then
            if [[ "$old_source" == "$source" && "$old_mode" == "$mode" ]]; then
                if ! write_nfs_state_entry "$mountpoint" "$source" "$docker_used" "no" "$mode"; then
                    return 1
                fi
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

        mount_unit="$(systemd-escape --path --suffix=mount "$mountpoint")"
        automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"
        if mountpoint -q "$mountpoint"; then
            mounted_source="$(findmnt -n -o SOURCE --mountpoint "$mountpoint" 2>/dev/null || true)"
            if [[ "$mounted_source" != "$old_source" ]]; then
                error "Le point $mountpoint est monté depuis '$mounted_source', pas depuis le partage géré '$old_source'. Aucun démontage automatique n'a été effectué."
                return 1
            fi
        fi
        replace_existing=1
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
            if ! write_nfs_state_entry "$mountpoint" "$source" "$docker_used" "no" "$mode"; then
                return 1
            fi
            return 0
        fi

    fi

    local options
    if [[ "$mode" == "automount" ]]; then
        options="defaults,_netdev,nofail,x-systemd.automount,x-systemd.mount-timeout=30s"
    else
        options="defaults,_netdev,nofail,x-systemd.mount-timeout=30s"
    fi

    # Prépare les deux fichiers en parallèle. Aucune modification n'est appliquée
    # tant que findmnt n'a pas validé la nouvelle table des systèmes de fichiers.
    fstab_tmp="$(mktemp /etc/fstab.prepare-vm.XXXXXX)"
    state_tmp="$(mktemp "${NFS_STATE_FILE}.XXXXXX")"
    state_backup="$(mktemp "${NFS_STATE_FILE}.backup.XXXXXX")"
    fstab_backup="$(mktemp /etc/fstab.prepare-vm-backup.XXXXXX)"

    if ! cp -a "$NFS_STATE_FILE" "$state_backup" || ! cp -a /etc/fstab "$fstab_backup"; then
        rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
        error "Impossible de sauvegarder les fichiers de configuration NFS. Aucun changement appliqué."
        return 1
    fi

    if [[ "$replace_existing" -eq 1 ]]; then
        if ! awk -v src="$old_source" -v mp="$mountpoint" 'BEGIN{removed=0} { if (!removed && $1==src && $2==mp && $3=="nfs") {removed=1; next} print } END{if (!removed) exit 1}' /etc/fstab > "$fstab_tmp"; then
            rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
            error "Impossible d'identifier exactement l'ancienne entrée NFS dans /etc/fstab."
            return 1
        fi
    else
        if ! cat /etc/fstab > "$fstab_tmp"; then
            rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
            error "Impossible de préparer /etc/fstab."
            return 1
        fi
    fi

    if ! awk -F '\t' -v mp="$mountpoint" '$1 != mp {print}' "$NFS_STATE_FILE" > "$state_tmp"; then
        rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
        error "Impossible de préparer le fichier d'état NFS."
        return 1
    fi

    printf '%s %s nfs %s 0 0\n' "$source" "$mountpoint" "$options" >> "$fstab_tmp"
    printf '%s\t%s\t%s\tyes\t%s\n' "$mountpoint" "$source" "$docker_used" "$mode" >> "$state_tmp"

    if ! findmnt --verify --tab-file "$fstab_tmp" >/dev/null 2>&1; then
        rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
        error "La nouvelle configuration /etc/fstab est invalide. Aucun changement appliqué."
        return 1
    fi

    chmod --reference=/etc/fstab "$fstab_tmp"
    chmod --reference="$NFS_STATE_FILE" "$state_tmp"

    # Le montage existant n'est arrêté qu'après validation complète de la nouvelle
    # table. En cas d'échec, la configuration et l'automontage précédents reviennent.
    if [[ "$replace_existing" -eq 1 ]]; then
        if systemctl is-active --quiet "$automount_unit"; then
            if ! systemctl stop "$automount_unit"; then
                restore_previous_nfs_mount "$mountpoint" "$old_mode"
                rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
                error "Impossible d'arrêter l'ancien automontage ; l'ancienne configuration est conservée."
                return 1
            fi
        fi
        if systemctl is-active --quiet "$mount_unit"; then
            if ! systemctl stop "$mount_unit"; then
                restore_previous_nfs_mount "$mountpoint" "$old_mode"
                rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
                error "Impossible d'arrêter l'ancien montage ; l'ancienne configuration a été conservée."
                return 1
            fi
        fi
        if mountpoint -q "$mountpoint" && ! umount -- "$mountpoint"; then
            restore_previous_nfs_mount "$mountpoint" "$old_mode"
            rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
            error "Le partage est encore utilisé et ne peut pas être démonté. Ancienne configuration conservée."
            return 1
        fi
        if mountpoint -q "$mountpoint"; then
            restore_previous_nfs_mount "$mountpoint" "$old_mode"
            rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
            error "Le point $mountpoint est toujours monté ; remplacement annulé."
            return 1
        fi
    fi

    if ! mv -f "$fstab_tmp" /etc/fstab; then
        restore_previous_nfs_mount "$mountpoint" "$old_mode"
        rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
        error "Impossible de remplacer /etc/fstab. L'ancienne configuration est conservée."
        return 1
    fi
    if ! mv -f "$state_tmp" "$NFS_STATE_FILE"; then
        cp -a "$fstab_backup" /etc/fstab
        restore_previous_nfs_mount "$mountpoint" "$old_mode"
        rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
        error "Impossible de remplacer le fichier d'état NFS. /etc/fstab a été restauré."
        return 1
    fi

    if ! refresh_docker_nfs_dependency; then
        cp -a "$fstab_backup" /etc/fstab
        cp -a "$state_backup" "$NFS_STATE_FILE"
        refresh_docker_nfs_dependency || true
        restore_previous_nfs_mount "$mountpoint" "$old_mode"
        rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
        error "Échec de rechargement systemd : l'ancienne configuration NFS a été restaurée."
        return 1
    fi

    mount_unit="$(systemd-escape --path --suffix=mount "$mountpoint")"
    automount_unit="$(systemd-escape --path --suffix=automount "$mountpoint")"

    if [[ "$mode" == "automount" ]]; then
        if systemctl start "$automount_unit"; then
            success "Automontage NFS activé : $mountpoint sera monté au premier accès."
        else
            cp -a "$fstab_backup" /etc/fstab
            cp -a "$state_backup" "$NFS_STATE_FILE"
            refresh_docker_nfs_dependency || true
            restore_previous_nfs_mount "$mountpoint" "$old_mode"
            rm -f "$fstab_tmp" "$state_tmp" "$state_backup" "$fstab_backup"
            error "L'unité $automount_unit n'a pas pu démarrer ; l'ancienne configuration a été restaurée."
            return 1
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

    # Sauvegarde horodatée conservée pour une restauration manuelle.
    if ! cp -a "$fstab_backup" "/etc/fstab.prepare-vm.$(date +%Y%m%d-%H%M%S).bak"; then
        warn "La configuration NFS est appliquée, mais sa sauvegarde horodatée n'a pas pu être créée."
    fi
    rm -f "$state_backup" "$fstab_backup"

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

check_system() {
    echo
    echo "============== DIAGNOSTIC DE PRÉPARATION =============="
    printf 'Système       : %s\n' "$PRETTY_NAME"
    printf 'Version       : Debian %s (%s)\n' "$DEBIAN_VERSION" "$DEBIAN_CODENAME"
    printf 'Architecture  : %s\n' "$(dpkg --print-architecture)"
    printf 'Nom d’hôte    : %s\n' "$(hostname)"
    printf 'Noyau         : %s\n' "$(uname -r)"
    echo

    local warnings=0 available_mb available_kb command_name
    available_mb="$(df -Pm / | awk 'NR == 2 {print $4}')"
    if [[ "$available_mb" =~ ^[0-9]+$ ]] && ((available_mb < 2048)); then
        warn "Espace libre sur / : ${available_mb} Mio (moins de 2 Gio)."
        warnings=$((warnings + 1))
    else
        success "Espace libre sur / : ${available_mb:-inconnu} Mio."
    fi

    available_kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || true)"
    if [[ "$available_kb" =~ ^[0-9]+$ ]] && ((available_kb < 524288)); then
        warn "Mémoire disponible : $((available_kb / 1024)) Mio (moins de 512 Mio)."
        warnings=$((warnings + 1))
    elif [[ "$available_kb" =~ ^[0-9]+$ ]]; then
        success "Mémoire disponible : $((available_kb / 1024)) Mio."
    else
        warn "Impossible de déterminer la mémoire disponible."
        warnings=$((warnings + 1))
    fi

    if [[ -d /run/systemd/system ]]; then
        success "systemd est actif."
    else
        warn "systemd ne semble pas actif ; ce script dépend de systemd pour Docker/NFS/QEMU."
        warnings=$((warnings + 1))
    fi

    for command_name in apt-get dpkg-query systemctl findmnt mount timeout; do
        if command -v "$command_name" >/dev/null 2>&1; then
            success "Commande disponible : $command_name"
        else
            warn "Commande manquante : $command_name"
            warnings=$((warnings + 1))
        fi
    done

    if getent ahosts deb.debian.org >/dev/null 2>&1; then
        success "Résolution DNS de deb.debian.org fonctionnelle."
    else
        warn "Impossible de résoudre deb.debian.org ; vérifie le réseau et le DNS."
        warnings=$((warnings + 1))
    fi

    if [[ -d /var/lib/apt/lists ]] && find /var/lib/apt/lists -maxdepth 1 -type f -name '*Packages*' -print -quit | grep -q .; then
        success "Index APT déjà présents."
    else
        warn "Aucun index APT Packages détecté ; une actualisation APT sera nécessaire."
        warnings=$((warnings + 1))
    fi

    echo
    if ((warnings == 0)); then
        success "Diagnostic terminé : aucun avertissement détecté."
    else
        warn "Diagnostic terminé avec $warnings avertissement(s). Corrige-les avant le déploiement des services."
    fi
    echo "======================================================="
    return 0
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
    printf 'completed_at=%s\n' "$(date --iso-8601=seconds)" > "$CONFIG_DIR/standards-completed"
    chmod 600 "$CONFIG_DIR/standards-completed"
    success "Le socle standards est marqué comme terminé."
}

# Préparation non interactive appelée par un profil spécialisé.
# Le profil demande le consentement avant d'appeler ce mode.
profile_bootstrap() {
    [[ "$EUID" -eq 0 ]] || { error "Le bootstrap Standards doit être exécuté en root."; return 1; }
    if [[ -f "$CONFIG_DIR/standards-completed" ]]; then
        command -v docker >/dev/null 2>&1 || { error "Le marqueur Standards existe mais Docker est absent. Corriger le socle manuellement avant de poursuivre."; return 1; }
        docker_start_and_verify
        ensure_docker_compose_plugin
        success "Socle Standards déjà terminé ; seuls les prérequis Docker/Compose ont été vérifiés."
        return 0
    fi

    warn "Bootstrap Standards : mise à niveau Debian, outils communs, mises à jour automatiques et Docker si absent."
    apt_update_upgrade
    install_essential_tools
    configure_automatic_updates

    if command -v docker >/dev/null 2>&1; then
        info "Docker existe déjà : aucune réinstallation ni remplacement."
        docker_start_and_verify
    else
        install_docker_debian
    fi
    docker info >/dev/null 2>&1 || { error "Docker n'est pas opérationnel après le bootstrap Standards."; return 1; }
    ensure_docker_compose_plugin

    printf 'completed_at=%s\n' "$(date --iso-8601=seconds)" > "$CONFIG_DIR/standards-completed"
    chmod 600 "$CONFIG_DIR/standards-completed"
    success "Bootstrap Standards terminé et enregistré."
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
    echo " 11. Diagnostic système (sans modification)"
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
            11) check_system; pause ;;
            0) echo "Fin du script."; exit 0 ;;
            *) warn "Option inconnue."; pause ;;
        esac
    done
}

if [[ "$PROFILE_BOOTSTRAP" -eq 1 ]]; then
    profile_bootstrap
elif [[ "$CHECK_ONLY" -eq 1 ]]; then
    check_system
else
    main
fi
