#!/usr/bin/env bash
# install.sh - Télécharge et lance la dernière version stable du préparateur Debian.

set -Eeuo pipefail

REPOSITORY="LinkNeo22/VM-preparation"
SCRIPT_ASSET="prepare-vm-debian.sh"
CHECKSUM_ASSET="${SCRIPT_ASSET}.sha256"

usage() {
    cat <<'EOF'
Installateur du script de préparation Debian.

Usage :
  bash install.sh [options du script]
  PREPARE_VM_VERSION=2.1.0 bash install.sh [options du script]

Par défaut, la dernière version stable publiée sur GitHub est téléchargée.
PREPARE_VM_VERSION permet de sélectionner une version précise (ex. 2.1.0).
Les options reçues sont transmises à prepare-vm-debian.sh.
EOF
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
    usage
    exit 0
fi

if [[ -n "${PREPARE_VM_VERSION:-}" ]]; then
    if [[ ! "${PREPARE_VM_VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        printf '[ERREUR] PREPARE_VM_VERSION doit respecter le format X.Y.Z (ex. 2.1.0).\n' >&2
        exit 2
    fi
    DOWNLOAD_BASE_URL="https://github.com/${REPOSITORY}/releases/download/v${PREPARE_VM_VERSION}"
else
    DOWNLOAD_BASE_URL="https://github.com/${REPOSITORY}/releases/latest/download"
fi

if ! command -v sha256sum >/dev/null 2>&1; then
    printf '[ERREUR] sha256sum est introuvable. Installe coreutils avant de continuer.\n' >&2
    exit 1
fi

if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    printf '[ERREUR] curl ou wget est nécessaire pour télécharger la version stable.\n' >&2
    exit 1
fi

umask 077
TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/prepare-vm-debian.XXXXXX")"
cleanup() {
    rm -rf -- "${TEMP_DIR}"
}
trap cleanup EXIT

download_file() {
    local url="$1"
    local destination="$2"

    if command -v curl >/dev/null 2>&1; then
        curl --fail --show-error --location \
            --retry 3 --retry-delay 2 \
            --connect-timeout 15 --max-time 300 \
            "$url" --output "$destination"
    else
        wget --tries=3 --timeout=30 --output-document="$destination" "$url"
    fi
}

SCRIPT_PATH="${TEMP_DIR}/${SCRIPT_ASSET}"
CHECKSUM_PATH="${TEMP_DIR}/${CHECKSUM_ASSET}"

printf '[INFO] Téléchargement de la version stable depuis GitHub...\n'
download_file "${DOWNLOAD_BASE_URL}/${SCRIPT_ASSET}" "${SCRIPT_PATH}"
download_file "${DOWNLOAD_BASE_URL}/${CHECKSUM_ASSET}" "${CHECKSUM_PATH}"

if [[ ! -s "${SCRIPT_PATH}" || ! -s "${CHECKSUM_PATH}" ]]; then
    printf '[ERREUR] Le script ou son fichier SHA-256 est vide ou absent.\n' >&2
    exit 1
fi

if ! (
    cd "${TEMP_DIR}"
    sha256sum --check --status "${CHECKSUM_ASSET}"
); then
    printf '[ERREUR] La vérification SHA-256 a échoué. Le script ne sera pas exécuté.\n' >&2
    exit 1
fi

VERSION_OUTPUT="$(bash "${SCRIPT_PATH}" --version)"
printf '[OK] %s vérifié : %s\n' "${SCRIPT_ASSET}" "${VERSION_OUTPUT}"
printf '[INFO] Lancement du préparateur Debian...\n'

# Si install.sh a été lancé avec « curl | bash », Bash a consommé son entrée
# standard pour lire l'installateur. Récupère alors le terminal pour conserver
# le menu interactif et ses saisies utilisateur.
if [[ -t 0 ]]; then
    bash "${SCRIPT_PATH}" "$@"
elif { exec 3</dev/tty; } 2>/dev/null; then
    bash "${SCRIPT_PATH}" "$@" <&3
else
    bash "${SCRIPT_PATH}" "$@"
fi
