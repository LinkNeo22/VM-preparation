#!/usr/bin/env python3
"""Génère une configuration Kea DHCPv4 après validation stricte du réseau."""
from __future__ import annotations

import argparse
import ipaddress
import json
import re
from pathlib import Path


def fail(message: str) -> None:
    raise SystemExit(f"[ERREUR] {message}")


def ipv4(value: str, label: str) -> ipaddress.IPv4Address:
    try:
        result = ipaddress.ip_address(value.strip())
    except ValueError:
        fail(f"{label} doit être une adresse IPv4 valide.")
    if not isinstance(result, ipaddress.IPv4Address):
        fail(f"{label} doit être une adresse IPv4.")
    if result.is_unspecified or result.is_multicast or result.is_loopback or result.is_link_local:
        fail(f"{label} ne peut pas être une adresse spéciale, multicast, loopback ou link-local.")
    return result


def build_config(args: argparse.Namespace) -> dict:
    if not re.fullmatch(r"[A-Za-z0-9_.:-]{1,64}", args.interface):
        fail("Nom d'interface invalide.")
    try:
        network = ipaddress.ip_network(args.subnet, strict=True)
    except ValueError as exc:
        fail(f"Sous-réseau invalide : {exc}")
    if not isinstance(network, ipaddress.IPv4Network) or network.prefixlen > 30:
        fail("Le sous-réseau doit être un réseau IPv4 avec au moins deux adresses hôtes utilisables.")

    interface_address = ipv4(args.interface_address, "Adresse IPv4 de l'interface")
    if interface_address not in network:
        fail("L'adresse IPv4 de l'interface choisie n'appartient pas au sous-réseau DHCP.")

    router = ipv4(args.router, "Passerelle")
    if router not in network or router in (network.network_address, network.broadcast_address) or router == interface_address:
        fail("La passerelle doit être une adresse hôte utilisable distincte de l'adresse du serveur Kea.")

    try:
        start_text, end_text = args.pool.split("-", 1)
    except ValueError:
        fail("La plage DHCP doit être au format IPv4_DEBUT-IPv4_FIN.")
    start = ipv4(start_text, "Début de plage")
    end = ipv4(end_text, "Fin de plage")
    if start not in network or end not in network or int(start) > int(end):
        fail("La plage DHCP doit être ordonnée et entièrement comprise dans le sous-réseau.")
    if start in (network.network_address, network.broadcast_address) or end in (network.network_address, network.broadcast_address):
        fail("La plage DHCP ne peut pas inclure l'adresse réseau ou broadcast.")
    if start <= router <= end:
        fail("La plage DHCP inclut la passerelle ; exclure les adresses réservées de la plage.")
    if start <= interface_address <= end:
        fail("La plage DHCP inclut l'adresse du serveur Kea ; exclure cette adresse de la plage.")

    dns_servers = []
    for item in args.dns.split(","):
        address = ipv4(item, "Serveur DNS")
        if address not in dns_servers:
            dns_servers.append(address)
    if not dns_servers:
        fail("Au moins un serveur DNS doit être fourni.")
    if any(start <= address <= end for address in dns_servers):
        fail("La plage DHCP inclut un serveur DNS déclaré ; exclure cette adresse de la plage.")

    if not 60 <= args.valid_lifetime <= 604800:
        fail("La durée du bail doit être comprise entre 60 et 604800 secondes.")

    return {
        "Dhcp4": {
            "interfaces-config": {
                "interfaces": [f"{args.interface}/{interface_address}"],
                "dhcp-socket-type": "raw"
            },
            "lease-database": {
                "type": "memfile",
                "persist": True,
                "name": "/var/lib/kea/dhcp4.leases",
                "lfc-interval": 3600
            },
            "valid-lifetime": args.valid_lifetime,
            "renew-timer": max(30, args.valid_lifetime // 4),
            "rebind-timer": max(45, args.valid_lifetime // 2),
            "authoritative": False,
            "subnet4": [{
                "id": 1,
                "subnet": str(network),
                "pools": [{"pool": f"{start} - {end}"}],
                "option-data": [
                    {"name": "routers", "data": str(router)},
                    {"name": "domain-name-servers", "data": ", ".join(map(str, dns_servers))}
                ]
            }],
            "loggers": [{
                "name": "kea-dhcp4",
                "severity": "INFO",
                "debuglevel": 0,
                "output-options": [{"output": "stdout"}]
            }]
        }
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--interface", required=True)
    parser.add_argument("--interface-address", required=True)
    parser.add_argument("--subnet", required=True)
    parser.add_argument("--pool", required=True)
    parser.add_argument("--router", required=True)
    parser.add_argument("--dns", required=True)
    parser.add_argument("--valid-lifetime", type=int, default=3600)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    config = build_config(args)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(config, indent=2) + "\n", encoding="utf-8")
    print(f"[OK] Configuration Kea DHCPv4 générée : {output}")


if __name__ == "__main__":
    main()
