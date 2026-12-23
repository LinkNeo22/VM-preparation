"""Minimal NetBox-Docker configuration, driven by environment variables."""
import os

DATABASES = {
    "default": {
        "NAME": os.environ.get("DB_NAME", "netbox"),
        "USER": os.environ["DB_USER"],
        "PASSWORD": os.environ["DB_PASSWORD"],
        "HOST": os.environ.get("DB_HOST", "postgres"),
        "PORT": os.environ.get("DB_PORT", ""),
    }
}

REDIS = {
    "tasks": {
        "HOST": os.environ.get("REDIS_HOST", "redis"),
        "PORT": int(os.environ.get("REDIS_PORT", "6379")),
        "PASSWORD": os.environ["REDIS_PASSWORD"],
        "DATABASE": int(os.environ.get("REDIS_DATABASE", "0")),
    },
    "caching": {
        "HOST": os.environ.get("REDIS_CACHE_HOST", "redis-cache"),
        "PORT": int(os.environ.get("REDIS_CACHE_PORT", "6379")),
        "PASSWORD": os.environ["REDIS_CACHE_PASSWORD"],
        "DATABASE": int(os.environ.get("REDIS_CACHE_DATABASE", "1")),
    },
}

SECRET_KEY = os.environ["SECRET_KEY"]
API_TOKEN_PEPPERS = {1: os.environ["API_TOKEN_PEPPER_1"]}
ALLOWED_HOSTS = os.environ.get("ALLOWED_HOSTS", "*").split()
CORS_ORIGIN_ALLOW_ALL = os.environ.get("CORS_ORIGIN_ALLOW_ALL", "false").lower() == "true"
GRAPHQL_ENABLED = os.environ.get("GRAPHQL_ENABLED", "true").lower() == "true"
WEBHOOKS_ENABLED = os.environ.get("WEBHOOKS_ENABLED", "true").lower() == "true"
SKIP_SUPERUSER = os.environ.get("SKIP_SUPERUSER", "true").lower() == "true"
