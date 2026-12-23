"""Client HTTP commun pour l'API officielle Portainer."""
from __future__ import annotations
import json
import re
import urllib.error
import urllib.request
from typing import Any
from urllib.parse import urlsplit

class PortainerAPIError(RuntimeError):
    """Erreur HTTP ou de transport Portainer sans données sensibles."""

class PortainerClient:
    def __init__(self, base_url: str, api_key: str, context=None, timeout: int = 40):
        parsed = urlsplit(base_url)
        if parsed.scheme != "https" or not parsed.netloc or parsed.username or parsed.password or parsed.query or parsed.fragment:
            raise ValueError("Fournir une URL HTTPS Portainer sans identifiants, paramètres ni fragment.")
        if not re.fullmatch(r"[A-Za-z0-9._~-]+", api_key.strip()):
            raise ValueError("Format du jeton API Portainer invalide.")
        self.base_url = base_url.rstrip("/")
        self.api_key = api_key.strip()
        self.context = context
        self.timeout = timeout

    def request(self, method: str, path: str, payload: dict | None = None) -> Any:
        url = self.base_url + "/api" + path
        body = None if payload is None else json.dumps(payload).encode("utf-8")
        request = urllib.request.Request(
            url, data=body, method=method.upper(),
            headers={"X-API-Key": self.api_key, "Accept": "application/json",
                     "Content-Type": "application/json"}
        )
        try:
            with urllib.request.urlopen(request, context=self.context, timeout=self.timeout) as response:
                raw = response.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")[:500]
            if payload and isinstance(payload.get("Env"), list):
                for item in payload["Env"]:
                    secret = str(item.get("value", ""))
                    if secret:
                        detail = detail.replace(secret, "[SECRET MASQUÉ]")
            raise PortainerAPIError(f"HTTP {exc.code} pour {path}: {detail}") from None
        except Exception as exc:
            raise PortainerAPIError(f"Connexion API impossible pour {path}: {exc}") from None


    def request_multipart(self, method: str, path: str, fields: dict[str, str]) -> Any:
        """Send a multipart/form-data request (required by Portainer endpoint creation)."""
        import secrets
        boundary = "----vm-preparation-" + secrets.token_hex(18)
        chunks = []
        for name, value in fields.items():
            if not re.fullmatch(r"[A-Za-z][A-Za-z0-9]*", name):
                raise ValueError("Nom de champ multipart invalide.")
            text = str(value)
            if "\\r" in text or "\\n" in text:
                raise ValueError("Valeur multipart contenant un retour à la ligne interdit.")
            chunks.extend((
                f"--{boundary}\\r\\n".encode(),
                f'Content-Disposition: form-data; name="{name}"\\r\\n\\r\\n'.encode(),
                text.encode("utf-8"),
                b"\\r\\n",
            ))
        chunks.append(f"--{boundary}--\\r\\n".encode())
        request = urllib.request.Request(
            self.base_url + "/api" + path,
            data=b"".join(chunks),
            method=method.upper(),
            headers={
                "X-API-Key": self.api_key,
                "Accept": "application/json",
                "Content-Type": f"multipart/form-data; boundary={boundary}",
            },
        )
        try:
            with urllib.request.urlopen(request, context=self.context, timeout=self.timeout) as response:
                raw = response.read()
                return json.loads(raw) if raw else {}
        except urllib.error.HTTPError as exc:
            detail = exc.read().decode("utf-8", "replace")[:500]
            for name, value in fields.items():
                if "secret" in name.lower() and value:
                    detail = detail.replace(str(value), "[SECRET MASQUÉ]")
            raise PortainerAPIError(f"HTTP {exc.code} pour {path}: {detail}") from None
        except Exception as exc:
            raise PortainerAPIError(f"Connexion API impossible pour {path}: {exc}") from None
