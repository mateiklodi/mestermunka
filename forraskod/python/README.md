# Programozott hálózatkonfiguráció (Python)

`generate.py` az `adatbazis/inventory.yaml` alapján, az ugyanebben a mappában lévő Jinja2 sablonokkal (`*.j2`) legenerálja
mind a 11 hálózati eszköz konfigurációját a `forraskod/konfigurációk/` mappába, plusz a kábelezési táblát.

## Futtatás (Windows)
```powershell
py -m pip install pyyaml jinja2
cd forraskod\python
py generate.py
```

## Sablonok
| Sablon | Eszközök | Mit állít be |
|--------|----------|--------------|
| `common.j2` | mind (kivéve ISP, ASA) | hostname, jelszavak, banner, SSH, VTY ACL 10 |
| `router.j2` | R-HQ, R-GYOR, R-DEB | interfészek, PPP CHAP, GRE + IPsec VPN, OSPFv2/v3, statikus default, NAT, DHCP, ACL |
| `mls.j2` | MLS1, MLS2 | VLAN-ok, Rapid PVST+, EtherChannel (LACP), HSRP, IPv6, OSPF |
| `access.j2` | SW-A1, SW-SRV, SW-GYOR, SW-DEB | access/trunk portok, nem használt portok tiltása |
| `asa.j2` | ASA 5506-X | outside/inside zónák, engedélyezett szolgáltatások ACL-je |
| `isp.j2` | ISP | internet szimuláció, statikus utak |

Módosítás menete: `inventory.yaml` átírása → `py generate.py` → az új konfig beillesztése az eszköz CLI-jébe.

