#!/usr/bin/env python3
"""Render a restrictive Unbound ACL from the actual Docker bridge and LAN interface."""
from __future__ import annotations

import argparse
import ipaddress
from pathlib import Path


def render(template_path: Path, output_path: Path, docker_cidr: str, lan_interface_cidr: str = "") -> None:
    try:
        docker_network = ipaddress.ip_network(docker_cidr, strict=False)
        if docker_network.version != 4 or not docker_network.is_private:
            raise ValueError("Le sous-réseau bridge Docker doit être un réseau IPv4 privé.")
        lan_network = None
        if lan_interface_cidr:
            interface = ipaddress.ip_interface(lan_interface_cidr)
            if interface.version != 4 or not interface.ip.is_private or not interface.network.is_private:
                raise ValueError("BIND_ADDRESS doit appartenir à un réseau IPv4 privé pour Unbound.")
            lan_network = interface.network
    except ValueError as exc:
        raise SystemExit(f"Configuration réseau Unbound invalide : {exc}") from exc

    config = template_path.read_text(encoding="utf-8")
    config = config.replace("__DOCKER_BRIDGE_CIDR__", str(docker_network))
    lan_rule = f"  access-control: {lan_network} allow" if lan_network else ""
    config = config.replace("#__LAN_ACCESS_CONTROL__", lan_rule)
    if "__DOCKER_BRIDGE_CIDR__" in config or "__LAN_ACCESS_CONTROL__" in config:
        raise SystemExit("Un marqueur de configuration Unbound n'a pas été remplacé.")
    output_path.write_text(config, encoding="utf-8")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--template", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--docker-cidr", required=True)
    parser.add_argument("--lan-interface-cidr", default="")
    args = parser.parse_args()
    render(args.template, args.output, args.docker_cidr, args.lan_interface_cidr)


if __name__ == "__main__":
    main()
