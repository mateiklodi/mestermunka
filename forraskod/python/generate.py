#!/usr/bin/env python3
"""
NordTech Kft. – programozott hálózatkonfiguráció (vizsgaremek).

Mit csinál?
  Beolvassa az adatbazis/inventory.yaml fájlt (címterv, eszközök, VLAN-ok, NAT, VPN),
  és Jinja2 sablonokból (templates/) legenerálja MINDEN hálózati eszköz konfigurációját
  a forraskod/konfiguraciok/<telephely>/<eszköz>.txt fájlokba, valamint egy
  kábelezési táblát (kabelezes.txt).

Miért jó?
  - Egy helyen kell módosítani (inventory.yaml), minden konfig konzisztens marad.
  - Elírás nem lehet két eszköz között (pl. HSRP VIP, IPsec kulcs, OSPF hálózatok).
  - Ellenőrzést is végez: duplikált IP-címeket keres.

Futtatás (Windows PowerShell):
  py -m pip install pyyaml jinja2
  py generate.py
"""
import ipaddress
import sys
from collections import Counter
from pathlib import Path

import yaml
from jinja2 import Environment, FileSystemLoader

ROOT = Path(__file__).resolve().parents[2]          # a projekt gyökérmappája (mestermunka / mestermunka-main)
INVENTORY = ROOT / "adatbazis" / "inventory.yaml"
OUT = ROOT / "forraskod" / "konfiguraciok"
TEMPLATES = Path(__file__).resolve().parent / "templates"

TEMPLATE_BY_ROLE = {"router": "router.j2", "mls": "mls.j2", "access": "access.j2",
                    "asa": "asa.j2", "isp": "isp.j2"}


def wildcard(mask: str) -> str:
    """255.255.255.0 -> 0.0.0.255 (OSPF network parancshoz)."""
    return ".".join(str(255 - int(o)) for o in mask.split("."))


def host(net: str, octet: int) -> str:
    """10.1.10.0 + 2 -> 10.1.10.2"""
    return str(ipaddress.IPv4Address(net) + octet)


def hq_vlans_for(device_name: str, dev: dict, vlans: list) -> list:
    """Az MLS-ek SVI adatai: saját IP (.2/.3), HSRP VIP (.1), IPv6 cím."""
    result = []
    for v in vlans:
        v = dict(v)
        if v.get("net"):
            v["ip"] = host(v["net"], dev["host_octet"])
            v["vip"] = host(v["net"], 1)
            v["wild"] = wildcard(v["mask"])
            if v.get("v6"):
                prefix = v["v6"].split("::/")[0]
                v["v6ip"] = f"{prefix}::{dev['host_octet']}/64"
        result.append(v)
    return result


def check_duplicate_ips(inv: dict) -> None:
    """Egyszerű ellenőrzés: ugyanaz az IPv4 cím nem szerepelhet két interfészen."""
    ips = []
    for d in inv["devices"].values():
        for i in d.get("interfaces", []):
            ips.append(i["ip"])
        for key in ("uplink", "outside", "inside", "tunnel", "mgmt"):
            if d.get(key):
                ips.append(d[key]["ip"])
    dup = [ip for ip, c in Counter(ips).items() if c > 1]
    if dup:
        sys.exit(f"HIBA: duplikált IP-cím(ek): {dup}")


def main() -> None:
    inv = yaml.safe_load(INVENTORY.read_text(encoding="utf-8"))
    check_duplicate_ips(inv)
    # hiányzó opcionális mező (pl. nincs DHCP pool) = üres, nem hiba
    env = Environment(loader=FileSystemLoader(TEMPLATES), keep_trailing_newline=True)

    hq_vlans = inv["vlans"]
    dhcp_server = inv["vm_lab"]["vms"]["DC01"]["ip"]
    count = 0
    for name, d in inv["devices"].items():
        ctx = {"name": name, "d": d, "g": inv["global"], "n": inv["nat"],
               "dhcp_server": dhcp_server, "vlans": [], "trunk_vlans": "", "has999": False}
        if d["role"] == "mls":
            ctx["vlans"] = hq_vlans_for(name, d, hq_vlans)
            ctx["trunk_vlans"] = "10,20,30,99,254"
        elif d["role"] == "access":
            if d.get("vlans_local"):
                ctx["vlans"] = d["vlans_local"]
            elif d.get("site") == "HQ":
                ctx["vlans"] = [v for v in hq_vlans if v["id"] != 254]
                ctx["trunk_vlans"] = "10,20,30,99"
                ctx["has999"] = True
        text = env.get_template(TEMPLATE_BY_ROLE[d["role"]]).render(**ctx)
        # üres sorok összevonása, hogy a beillesztés tiszta legyen
        lines = [ln.rstrip() for ln in text.splitlines()]
        clean = "\n".join(ln for i, ln in enumerate(lines) if ln or (i and lines[i - 1]))
        site = d.get("site", "ISP")
        (OUT / site).mkdir(parents=True, exist_ok=True)
        (OUT / site / f"{name}.txt").write_text(clean.strip() + "\n", encoding="utf-8")
        count += 1

    # kábelezési tábla a Packet Tracer összeépítéshez
    rows = [f"{l['a']:<16} <-> {l['b']:<18} {l['cable']}" for l in inv["links"]]
    (OUT / "kabelezes.txt").write_text(
        "NordTech – kabelezesi tabla (Packet Tracer)\n" + "\n".join(rows) + "\n", encoding="utf-8")
    print(f"Kész: {count} eszközkonfig + kabelezes.txt -> {OUT}")


if __name__ == "__main__":
    main()
