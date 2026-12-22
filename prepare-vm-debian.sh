#!/usr/bin/env bash
# Point d'entrée historique conservé pour compatibilité.
# L'implémentation canonique du socle commun est dans profiles/standards/.
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$SCRIPT_DIR/profiles/standards/prepare-vm-debian.sh" "$@"
