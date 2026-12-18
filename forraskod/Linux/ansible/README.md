# Ansible – automatikus szoftvertelepítés Linuxon

Az LNX01 (10.1.100.20) SSH-n keresztül telepíti a programokat az LNXCL01 kliensre (10.1.100.30).

| Fájl | Feladat |
|------|---------|
| `futtatas.sh` | előkészíti az Ansible-t és lefuttatja a playbookot |
| `telepites.yml` | a playbook: htop, curl, ldap-utils, smbclient, cups-client |
| `inventory.ini` | a kezelt kliensek listája |
| `ansible.cfg` | az Ansible alapbeállításai ehhez a mappához |

Futtatás az LNX01-en, a saját felhasználóval (nem `sudo`-val): `bash futtatas.sh`. A teljes telepítéskor az indító 14. lépése futtatja.
