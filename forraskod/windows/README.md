# Windows Server 2022 (DC01) – szerver-szkriptek

NordTech Kft. vizsgaremek. A DC01 minden kötelező szerverszolgáltatást nyújt; minden szolgáltatás egy szkript.
Adatforrás: `adatbazis/inventory.yaml` (vm_lab) és `adatbazis/users.csv`.

| Szkript | Szolgáltatás | Követelmény |
|---------|--------------|-------------|
| `00_telepites_mind.ps1` | a 01–06 szkriptek automatikus, sorrendi futtatása (újraindítások után is folytatja) | automatizált telepítés |
| `01_ad.ps1` | AD DS `nordtech.local` + AD-integrált DNS, OU-k, csoportok, felhasználók a `users.csv`-ből | címtár, DNS |
| `02_dhcp.ps1` | DHCP hatókör 10.1.100.100–179 (Linux Kea: .180–199, split-scope) | DHCP |
| `03_iis.ps1` | IIS, HTTPS önaláírt tanúsítvánnyal – `https://intranet.nordtech.local` | HTTP/HTTPS |
| `04_share_print.ps1` | SMB `\\DC01\Kozos`, `\\DC01\Penzugy` AD-csoport jogokkal + `\\DC01\NT-Nyomtato` (fizikai nyomtató nincs: helyi fájlport `C:\Nyomtatas\nt-nyomtato.prn`) | fájl- és nyomtatómegosztás |
| `05_backup.ps1` | Windows Server Backup, napi 21:00, C: + rendszerállapot → E: (2. lemez) | automatikus mentés |
| `06_gpo_software.ps1` | GPO „Chrome telepites” → Chrome MSI a CL01-re; `NoAutoUpdate` = 1 a kliensekre a telepítés és a tesztek idejére | automatikus szoftvertelepítés |
| `07_cl01_join.ps1` | (CL01-en) átnevezés CL01-re + beléptetés a tartományba, OU=Szamitogepek; a 2. futáskor helyi `NT-Nyomtato` (x86 Generic / Text Only illesztő, port `\\DC01\NT-Nyomtato`) | tartományi kliens |

## Teljes telepítés egyetlen paranccsal (ajánlott, a gazdagépen)
```powershell
powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\01_telepites_indito.ps1
```
A projekt gyökérmappájából (klónozva `mestermunka`, zipként letöltve `mestermunka-main`) indítva kézi lépés nélkül létrehozza a VM-eket, bemásolja a szkripteket, és lefuttatja
a DC01-en a `00_telepites_mind.ps1`-et, a CL01-en a `07_cl01_join.ps1`-et, az LNX01-en a `00_mind.sh`-t,
az LNXCL01-en a `00_kliens_lnxcl01.sh`-t, végül az Ansible-t. Részletek: `..\virtualbox\README.md`.
Az alábbi szakaszok a szkriptek egyenkénti, kézi futtatását írják le (hibakereséshez).

## VirtualBox előkészítés – szkripttel (`..\virtualbox\00_vm_import.ps1`, a gazdagépen)
```powershell
powershell -ExecutionPolicy Bypass -File ..\virtualbox\00_vm_import.ps1 -OvaMappa '<az OVA-k mappája>' -Cel '<meghajtó>:\VMs'
```
Létrehozza a 4 VM-et (DC01, CL01, LNX01, LNXCL01 klón) a `-Cel` mappa alatt: 1. hálókártya = belső hálózat `NT-LAN`
(a Windowsban „Ethernet”), 2. kártya = `NT-NAT` NAT-hálózat (csak internet), a DC01 **2. virtuális lemezét** (50 GB,
dinamikus, a mentéshez), és beállítja a RAM-ot / vCPU-t. GUI-s lépés nincs; többször is futtatható.
- A teljes `mestermunka-main` mappa kerüljön a DC01-re (`C:\mestermunka-main`), mert a `01_ad.ps1` a `..\..\adatbazis\users.csv`-t olvassa.

## Futtatási sorrend – automatikusan (DC01, rendszergazdai PowerShell, egyszer)
```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
cd C:\mestermunka-main\forraskod\windows
.\00_telepites_mind.ps1
```
A szkript „NT-Telepites” ütemezett feladatként (SYSTEM, gépinduláskor) regisztrálja magát, így a
`01_ad.ps1` két újraindítása után magától folytatja, majd sorban lefuttatja a 02–06 szkripteket.
Közben nem kell belépni és semmit sem kell kézzel indítani (teljes idő kb. 30–60 perc).
- Állapot: `C:\nt_logs\allapot.txt` (lépésenként OK / HIBA / IDOTULLEPES, a végén `KESZ`)
- Naplók: `C:\nt_logs\<lépés>.log`; a kész lépéseket a `<lépés>.kesz` jelzőfájl mutatja (újrafuttatáskor kimaradnak)
- Hiba esetén a javítás után elég újraindítani a gépet (vagy újra futtatni a szkriptet): a hibás lépéstől folytatja.
- Belépés az AD után: `NORDTECH\Rendszergazda` (a magyar telepítésen ez a beépített rendszergazda neve).

### Alternatíva: kézi futtatás szkriptenként
```powershell
.\01_ad.ps1      # 1. futás: IP + név -> újraindul
.\01_ad.ps1      # 2. futás: AD DS erdő -> újraindul (belépés: NORDTECH\Rendszergazda)
.\01_ad.ps1      # 3. futás: DNS, OU-k, felhasználók (megvárja, amíg az AD elindul)
.\02_dhcp.ps1
.\03_iis.ps1
.\04_share_print.ps1
.\05_backup.ps1
.\06_gpo_software.ps1   # GPO + gépindítási szkript (msiexec /qn), kézi GPO-beállítás nem kell
```
Ha a hálókártya neve nem „Ethernet”: `.\01_ad.ps1 -InterfaceAlias "Ethernet 2"` (név: `Get-NetAdapter`).

## CL01 beléptetése a tartományba (CL01, helyi rendszergazdai PowerShell)
A DC01 telepítése után (`allapot.txt` végén `KESZ`) másold a `07_cl01_join.ps1`-et a CL01-re, és futtasd:
```powershell
Set-ExecutionPolicy -Scope Process Bypass -Force
.\07_cl01_join.ps1      # alapértelmezés: -DcIP 10.1.100.10 -Felhasznalo NORDTECH\Rendszergazda -InterfaceAlias Ethernet
```
A szkript a belső kártya DNS-ét a DC01-re állítja (a NAT-kártya a saját NAT-feloldóját tartja meg), megvárja a tartományvezérlőt, a gépet CL01-re nevezi és jelszókérés nélkül
belépteti az `OU=Szamitogepek,OU=NordTech` egységbe, majd újraindítja. Ha a gép már tag, csak jelzi.
Ha a DC01 rendszergazdai jelszava eltér a demó jelszótól: `.\07_cl01_join.ps1 -Jelszo '...'`. Napló: `C:\nt_logs\07_cl01_join.log`.

Az újraindítás után a „Chrome telepites” GPO gépindítási szkriptje (msiexec /qn) bejelentkezés előtt
feltelepíti a Chrome-ot (mért idő: kb. 2 perc). Napló a kliensen: `C:\Windows\Temp\chrome_gpo_telepites.log`.

## Ellenőrzés (tesztdokumentációhoz)
| Szolgáltatás | Parancs / lépés | Várt eredmény |
|--------------|-----------------|---------------|
| AD | `Get-ADUser -Filter * -SearchBase "OU=NordTech,DC=nordtech,DC=local"` | 6 felhasználó |
| DNS | CL01: `nslookup lnx01.nordtech.local` és `nslookup 10.1.100.20` | 10.1.100.20 / lnx01.nordtech.local |
| DHCP | CL01: `ipconfig /all`; DC01: `Get-DhcpServerv4Lease -ScopeId 10.1.100.0` | cím .100–.179 (DC01) vagy .180–.199 (Kea, LNX01) közül – amelyik szerver előbb válaszol; DNS .10 és .20 |
| HTTPS | CL01 böngésző: `https://intranet.nordtech.local` | NordTech intranet oldal (tanúsítvány-figyelmeztetéssel) |
| Fájl | CL01, `szabo.eva` → `\\DC01\Penzugy` írható; `kovacs.anna` → hozzáférés megtagadva | csoportjogok működnek |
| Nyomtató | CL01: a `07_cl01_join.ps1` által létrehozott helyi `NT-Nyomtato` (x86 Generic / Text Only, port `\\DC01\NT-Nyomtato`), tesztoldal | a nyomtatás megjelenik a DC01 `C:\Nyomtatas\nt-nyomtato.prn` fájljában |
| Mentés | `wbadmin get versions`; Feladatütemező / wbadmin.msc | ütemezés 21:00; próbamentés sikeres |
| GPO | CL01: `gpresult /r`, Start menü | „Chrome telepites” alkalmazva, Chrome telepítve |

Demó jelszavak (csak vizsgalabor): DSRM `Admin123!`, felhasználók `Nordtech2026!` (`users.csv`),
tartományi rendszergazda `NORDTECH\Rendszergazda` / `Jelszo1` (a DC01 helyi rendszergazdai jelszava a telepítés előtt; a `07_cl01_join.ps1` alapértéke).

## Hibakezelés
- Minden szkript `$ErrorActionPreference = 'Stop'` beállítással fut: bármely hiba megállítja, a `00_telepites_mind.ps1` HIBA-t ír és nem nulla kóddal lép ki. Kivétel: a `04_share_print.ps1` első `icacls` hívása és a `02_dhcp.ps1` `netsh dhcp add securitygroups` hívása, ezek kilépési kódját a szkript nem nézi; az eredményüket a T105 és a T102 teszt ellenőrzi.
- A `-ErrorAction SilentlyContinue` csak létezés-ellenőrzésben szerepel (`if (-not (Get-... -ErrorAction SilentlyContinue)) { létrehozás }`), illetve várakozó ciklusban (`try { ... } catch { }` + időkorlát, utána hibaüzenet) – ezek szándékosak, hibát nem nyelnek el.
- A natív parancsok (wbadmin) kilépési kódját a szkript ellenőrzi, és a parancs saját hibaüzenetét is kiírja.
