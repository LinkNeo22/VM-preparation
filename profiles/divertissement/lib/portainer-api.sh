#!/usr/bin/env bash
# Bibliothèque interne : appels sécurisés à l'API officielle Portainer.
portainer_api_init() {
  local token
  [[ -n "${PORTAINER_URL:-}" ]] || { echo "[ERREUR] PORTAINER_URL absent." >&2; return 1; }
  [[ -n "${API_KEY_FILE:-}" && -r "$API_KEY_FILE" ]] || { echo "[ERREUR] Fichier de clé API Portainer absent ou illisible." >&2; return 1; }
  token="$(<"$API_KEY_FILE")"
  [[ "$token" =~ ^[A-Za-z0-9._~-]+$ ]] || { echo "[ERREUR] Format de clé API Portainer invalide." >&2; return 1; }
  CURL_CONFIG="$(mktemp)"
  chmod 0600 "$CURL_CONFIG"
  printf 'header = "X-API-Key: %s"\n' "$token" > "$CURL_CONFIG"
  unset token
  trap 'rm -f "${CURL_CONFIG:-}"' EXIT
}
portainer_api() {
  local method="$1" path="$2" body_file="${3:-}"
  local response status
  local -a args
  response="$(mktemp)"
  args=(--silent --show-error --connect-timeout 10 --max-time 180
        --config "$CURL_CONFIG" --output "$response" --write-out '%{http_code}'
        --request "$method")
  if [[ -n "${CA_CERT:-}" ]]; then
    [[ -r "$CA_CERT" ]] || { rm -f "$response"; echo "[ERREUR] Certificat CA illisible." >&2; return 1; }
    args+=(--cacert "$CA_CERT")
  fi
  if [[ -n "$body_file" ]]; then
    args+=(--header "Content-Type: application/json" --data-binary "@$body_file")
  fi
  if ! status="$(curl "${args[@]}" "${PORTAINER_URL%/}/api$path")"; then
    rm -f "$response"
    echo "[ERREUR] Connexion à l'API Portainer impossible." >&2
    return 1
  fi
  if [[ ! "$status" =~ ^2[0-9][0-9]$ ]]; then
    echo "[ERREUR] API Portainer HTTP $status sur $path." >&2
    if [[ -s "$response" ]]; then jq -r '.message // .details // empty' "$response" 2>/dev/null >&2 || true; fi
    rm -f "$response"
    return 1
  fi
  cat "$response"
  rm -f "$response"
}
