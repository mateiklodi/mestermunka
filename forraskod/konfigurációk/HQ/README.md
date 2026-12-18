# Budapest (központ)

| Fájl | Eszköz | Feladat |
|------|--------|---------|
| `R-HQ.txt` | Cisco 2911 | határrouter: statikus és dinamikus NAT, soros PPP/CHAP Győr felé, GRE over IPsec VPN Debrecen felé, OSPFv2/OSPFv3 |
| `MLS1.txt`, `MLS2.txt` | Catalyst 3650 | VLAN-ok közti routing, HSRP v2, LACP EtherChannel, Rapid PVST+, OSPF |
| `SW-A1.txt` | Catalyst 2960 | hozzáférési kapcsoló: VLAN 10, 20, 30, 99; kettős uplink az MLS-ek felé |
| `SW-SRV.txt` | Catalyst 2960 | szerverkapcsoló: VLAN 100, az ASA mögött |
| `ASA.txt` | ASA 5506-X | a szerver-VLAN tűzfala (outside 10.1.254.6/29, inside 10.1.100.1/24) |
