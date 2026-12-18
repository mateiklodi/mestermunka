# Hálózati eszközök konfigurációi

A 11 eszköz kész konfigurációja telephelyenként, és a kábelezési tábla. A fájlokat a `../python/generate.py` állítja elő
az `adatbazis/inventory.yaml` alapján, ezért módosítani az adatbázist vagy a sablont kell, nem a `.txt` fájlt.

| Mappa / fájl | Eszközök |
|--------------|----------|
| `HQ/` | Budapest: R-HQ, MLS1, MLS2, SW-A1, SW-SRV, ASA |
| `GYOR/` | Győr: R-GYOR, SW-GYOR |
| `DEB/` | Debrecen: R-DEB, SW-DEB |
| `ISP/` | a szolgáltatót szimuláló router |
| `kabelezes.txt` | melyik port melyikhez csatlakozik (22 kábel) |

Beillesztés a Packet Tracerben: az eszköz CLI fülén `enable`, `configure terminal`, majd a fájl tartalma (**Paste**).
Az R-HQ és az R-DEB esetén előbb a `securityk9` licencet kell bekapcsolni (a fájl első sorai leírják).
