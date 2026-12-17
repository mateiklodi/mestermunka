# Linux szerver (LNX01) – telepítő szkriptek

Cél: Ubuntu Server VM **LNX01, 10.1.100.20/24**, átjáró 10.1.100.1, VirtualBox belső hálózat `NT-LAN`.
Minden szkript önállóan, rootként fut, és többször is lefuttatható. A demó jelszavak a szkriptek elején vannak.

## Teljes telepítés egyetlen paranccsal (ajánlott, a gazdagépen)
```powershell
powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\01_telepites_indito.ps1
```
A projekt gyökérmappájából (klónozva `mestermunka`, zipként letöltve `mestermunka-main`) indítva kézi lépés nélkül létrehozza a VM-eket, bemásolja a szkripteket, és lefuttatja
a DC01-en a `00_telepites_mind.ps1`-et, a CL01-en a `07_cl01_join.ps1`-et, az LNX01-en a `00_mind.sh`-t,
az LNXCL01-en a `00_kliens_lnxcl01.sh`-t, végül az Ansible-t. Részletek: `..\virtualbox\README.md`.
A `00_mind.sh` és a `00_kliens_lnxcl01.sh` a telepítés és a tesztek idejére tiltja az automatikus frissítést (a futót szabályosan leállítja); a `frissites_visszaengedes.sh`-t az indító a sikeres tesztek után futtatja.
Az alábbi szakaszok a szkriptek egyenkénti, kézi futtatását írják le (hibakereséshez).

## 0. Előkészítés (egyszer)
1. A VM-eket a `../virtualbox/00_vm_import.ps1` hozza létre (LNX01 és LNXCL01: 1. `NT-LAN` belső, 2. `NT-NAT` internet).
2. A teljes `mestermunka-main` mappa átmásolása a VM-re (pl. `scp -r mestermunka-main felh@<IP>:~`), majd `cd ~/mestermunka-main/forraskod/linux`. Az `01_ldap.sh` a `../../adatbazis/users.csv`-t olvassa.
3. A statikus IP-t a `00_mind.sh` magától beállítja (lásd lent); kézi beállítás csak a szkriptenkénti futtatáshoz kell.

## 1. Futtatás – automatikusan (ajánlott)
```bash
sudo bash 00_mind.sh                  # vagy: sudo IFACE=enp0s3 bash 00_mind.sh
bash ansible/futtatas.sh              # NEM sudo-val, a saját felhasználóddal; soha nem kérdez
```
Az LNXCL01-en előtte (egyszer): `sudo bash 00_kliens_lnxcl01.sh` – gépnév `lnxcl01`, 10.1.100.30/24, belső DNS, `openssh-server`.
- A `00_mind.sh` először a belső kártyára (amelyiken NEM az alapértelmezett NAT-útvonal van, vagy amit az `IFACE` megad)
  beállítja a 10.1.100.20/24 címet és a belső DNS-t (`/etc/netplan/60-nordtech.yaml`, `~.` keresési tartomány:
  minden névfeloldás a belső DNS-en megy; kimarad, ha már így van), a gépnevet `lnx01`-re állítja,
  majd sorban futtatja a 01–06 szkripteket, egyenként 20 perces időkorláttal; az első hibánál megáll.
  A NAT-kártya DHCP-s DNS-ét csak a `03_bind9.sh` sikere után kapcsolja ki (addig a DC01 DNS-e még nem biztosan él,
  és az apt a NAT DNS-ével éri el a tükröt); utána minden névfeloldás a belső DNS-en megy.
- Napló: `/var/log/nordtech/<szkript>.log`, állapot: `/var/log/nordtech/allapot.txt` (OK / HIBA / IDOTULLEPES, a végén KESZ).
- Az apt hívások 10 percig várnak a csomagkezelő zárolására (pl. háttérben futó automatikus frissítés), és nem kérdeznek.
- `ansible/futtatas.sh`: nem kérdez semmit. A kliens jelszava a `CEL_JELSZO` változóból jön (alapértelmezés: a labor
  bemutató jelszava), sshpass + ideiglenes, 600-as jogú vars-fájl a sudo jelszóhoz. Ha az LNX01 sudo jelszava más: `HELYI_JELSZO='...'`.

## 2. Alternatíva: kézi futtatás szkriptenként
Statikus IP a belső kártyára (`ip -br a` mutatja a nevét, pl. `enp0s3`), `/etc/netplan/60-nordtech.yaml`:
```yaml
network:
  version: 2
  ethernets:
    enp0s3:
      dhcp4: false
      addresses: [10.1.100.20/24]
      nameservers: {addresses: [10.1.100.20, 10.1.100.10], search: [nordtech.local, "~."]}
```
Majd: `sudo chmod 600 /etc/netplan/60-nordtech.yaml && sudo netplan apply`, és a szkriptek sorban:

| # | Parancs | Szolgáltatás | Ellenőrzés |
|---|---------|--------------|------------|
| 1 | `sudo bash 01_ldap.sh` | OpenLDAP, `dc=nordtech,dc=hu`, felhasználók és G_* csoportok a `users.csv`-ből | `ldapsearch -x -b dc=nordtech,dc=hu uid` |
| 2 | `sudo bash 02_kea.sh` | Kea DHCP, 10.1.100.180–199 (split-scope a Windows .100–.179 mellett), domain: nordtech.hu | `cat /var/lib/kea/kea-leases4.csv` |
| 3 | `sudo bash 03_bind9.sh` | BIND9, zóna `nordtech.hu` + fordított zóna, továbbítók 8.8.8.8 és 1.1.1.1, `nordtech.local` → DC01 | `dig @10.1.100.20 www.nordtech.hu`, `dig @10.1.100.20 intranet.nordtech.local` |
| 4 | `sudo bash 04_apache.sh` | Apache2, HTTP→HTTPS, self-signed tanúsítvány | böngésző: `https://10.1.100.20` |
| 5 | `sudo bash 05_samba_cups.sh` | Samba `\\10.1.100.20\kozos` + CUPS-PDF nyomtató | Windowsról: `\\10.1.100.20` (nordtech.felh / Jelszo123!) |
| 6 | `sudo bash 06_backup.sh` | cron 02:00, tar.gz a `/backup`-ba, 7 nap rotáció | `ls -lh /backup`, `cat /etc/cron.d/nordtech-backup` |
| 7 | `bash ansible/futtatas.sh` (NEM sudo) | Ansible: csomagtelepítés SSH-n LNXCL01-re (10.1.100.30) | a playbook végén kiírt csomagverziók |

A 7. lépés előtt LNXCL01 fusson, és fusson le rajta a `sudo bash 00_kliens_lnxcl01.sh` (IP 10.1.100.30, `openssh-server`).

## 3. Fájlok
- `00_mind.sh` – netplan, gépnév, DNS + a 01–06 szkriptek automatikus futtatása, naplózással
- `00_kliens_lnxcl01.sh` – az LNXCL01 kliens előkészítése (gépnév, IP, DNS, SSH)
- `01_ldap.sh` … `06_backup.sh` – szolgáltatásonként egy szkript
- `ansible/inventory.ini` – célgépek, `ansible/ansible.cfg` – alapbeállítás
- `ansible/telepites.yml` – playbook (htop, curl, ldap-utils, smbclient, cups-client)
- `ansible/futtatas.sh` – Ansible telepítés, SSH kulcs, ping, playbook (`CEL_JELSZO`-val jelszókérés nélkül)
- `teszt_T101-T108.sh` – a Linux-oldal T101–T109 tesztjei (a fájlnév történeti) PASS/FAIL ítélettel (LNX01-en, a kliensoldali részek az LNXCL01-en); hiba esetén kilépési kód 1. A gazdagépről a `..\virtualbox\02_tesztek.ps1` futtatja, a Windows-oldallal együtt.

## 4. Demó jelszavak
LDAP admin: `cn=admin,dc=nordtech,dc=hu` / `Admin123!` · LDAP felhasználók: a `users.csv` jelszo oszlopa · Samba: `nordtech.felh` / `Jelszo123!`

