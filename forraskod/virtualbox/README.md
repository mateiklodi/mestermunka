# VirtualBox – a NordTech prototípus létrehozása és teljes telepítése a gazdagépről

## Egyetlen parancs (telepítés + tesztek)
A projekt gyökérmappájából (a GitHub-repó klónozva `mestermunka`, zipként letöltve `mestermunka-main` nevű; a szkriptek a saját helyükhöz képest dolgoznak, a mappanév nem számít), sima (nem rendszergazdai) PowerShellben:
```powershell
powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\01_telepites_indito.ps1
```
- Létrehozza és telepíti a négy VM-et, majd a 15. lépésben lefuttatja a T101–T109 teszteket is (Kicsi profilban páronként, lásd *Erőforrások*).
- A tesztek kihagyhatók a `-NemTesztel` kapcsolóval.
- Kilépési kód:
  - 0: minden lépés és minden teszt rendben;
  - 1: hiba volt egy lépésben vagy tesztben;
  - 2: előfeltétel-hiba (lásd lent).
- Csak az előfeltételek ellenőrzése, semmi nem jön létre:
  ```powershell
  powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\01_telepites_indito.ps1 -CsakEllenorzes
  ```

### Mi kell egy másik gépen
- **Operációs rendszer és szoftverek:**
  - Windows 10/11, 64 bites;
  - VirtualBox 7.1.16 (ezzel tesztelve; a 7.1.10 előtti változatokhoz lásd lent, *VirtualBox-verzió*);
  - a Windows beépített OpenSSH-kliense (`ssh.exe`, `scp.exe`, `ssh-keygen.exe`).
- **A három OVA, alapból a projekt gyökérmappája mellett** (a szülőmappában; másik hely: `-OvaMappa <mappa>`):
  - `Windows Server 2022 HU beallitva (Jelszo1).ova`
  - `Windows 10 Enterprise LTSC 32 (jelszó_ a).ova`
  - `Ubuvizsga2025.ova`
- **Erőforrások:**
  - Lemez: legalább 80 GB szabad hely a cél meghajtón. Mérve: egy teljes készlet kb. 58 GB.
    A cél alapból `<a projekt gyökérmappájának meghajtója>:\VMs`, másik hely: `-Cel <mappa>`.
  - RAM: Teljes profil: legalább 24 GB (32 GB ajánlott), a négy VM együtt kb. 15 GB-ot kap; Kicsi profil: legalább 8 GB.
  - CPU: 6 processzormag ajánlott (a VM-ek együtt 4 vCPU-t kapnak).
  - **8 GB RAM-os gépen:** `-Profil Kicsi` (az alapértelmezett `-Profil Auto` 24 GB alatt ezt választja magától) – lásd lent, *Profilok*.
- **Internet a vendégeknek** (NAT): csomagtelepítés, Chrome letöltése; a NAT-hálózat a telepítés után is bekötve marad, a gépek ezen érik el az internetet (H058).
- **VirtualBox-verzió:** a 7.1.10 előtti `VBoxManage` Windows-gazdán a `guestcontrol run` végén összeomolhat (VirtualBox bug #22175, 7.1.6-on mérve: a kimenet és a kilépési kód elvész, a vendégen a parancs lefut). Az indító és a tesztek ezért a vendég eredményét egyedi jelölőfájlból olvassák ki (KEZDET / VEGE + NT_RC), így 7.1.6-tal is megbízhatóan működnek; az előfeltétel-ellenőrzés 7.1.10 alatt figyelmeztet.
- **A Hyper-V maradhat bekapcsolva:** a VirtualBox ilyenkor lassabb (NEM) módban fut, de működik.

### Hová kerülnek a fájlok
Minden útvonal a szkript helyéhez képest számolódik, így bármely gépen és meghajtón működik:
- VM-ek és lemezek: `<cél>`;
- ideiglenes fájlok: `<cél>\tmp`;
- napló: `<a projekt gyökérmappájának szülője>\teszt_kimenetek\indito_<idő>.log`, mellette `_osszesites.md`;
- tesztkimenetek: ugyanebben a mappában, `vegleges_*_T101-T108.txt` (a fájlnév történeti, a kimenet a T109-et is tartalmazza).

## Szkriptek
| Szkript | Feladat |
|---|---|
| `00_vm_import.ps1` | NAT-hálózat (`NT-NAT`, 10.0.3.0/24, SSH-porttovábbítás 127.0.0.1:2223 → LNX01, :2224 → LNXCL01), az OVA-k importja, hálókártyák (1. `NT-LAN` belső, 2. `NT-NAT`), DC01 50 GB mentési lemez, LNXCL01 csatolt klón, RAM/vCPU |
| `01_telepites_indito.ps1` | a teljes telepítés lépésenként (lásd lent), időkorláttal, naplóval, összesítő táblával |
| `02_tesztek.ps1` | a T101–T109 tesztek mindkét oldalon, PASS/FAIL ítélettel (lásd „Tesztek”); Kicsi profilban páronként (`-Oldal Windows`, `Linux`) és a kereszt-fázisban (`-Oldal Kereszt`) |
| `03_bemutato_valtas.ps1` | csak Kicsi profilhoz: bemutató-váltó (`-Mod Windows`, `Linux`, `Kereszt`, `Mentes`) – lásd *Kicsi profil* |

## Az indító lépései
| # | Lépés | Hogyan |
|---|---|---|
| 1 | VM-ek létrehozása, ha hiányoznak | `00_vm_import.ps1` |
| 2 | DC01, LNX01 indítása | `VBoxManage startvm --type headless` |
| 3 | DC01 vendég-előkészítés | ha nincs Guest Additions: GA-ISO csatolása, telepítés a konzolra gépelve (Ctrl+Alt+Del, belépés, Win+R) |
| 4 | LNX01 vendég-előkészítés | ha nincs SSH: generált ISO (`s.sh` + a gazdagép kulcsa), openssh-server telepítése a konzolon (tty3) |
| 5 | LNXCL01 klón | az előkészített LNX01 „alap” pillanatképéről |
| 6–7 | szkriptek bemásolása | `guestcontrol copyto` (Windows), `scp` (Linux); `forraskod\windows` / `forraskod\Linux` + `adatbazis` |
| 8–10 | DC01 `00_telepites_mind.ps1` (SYSTEM ütemezett feladat, újraindításokon át) és LNX01 `00_mind.sh` párhuzamosan | a vendég állapotfájlja alapján várunk (`C:\nt_logs\allapot.txt` → `KESZ`, `/var/log/nordtech/allapot.txt` → `mind KESZ`) |
| 11 | CL01: `07_cl01_join.ps1` | tartományba léptetés, újraindulás után a tagság ellenőrzése |
| 12 | CL01: Chrome a GPO-ból, nyomtató | `chrome.exe` megjelenése; a `07_cl01_join.ps1` ismét: helyi `NT-Nyomtato` (x86 Generic / Text Only illesztő, port: `\\DC01\NT-Nyomtato`) – a 32 bites kliens Point and Printtel nem tud csatlakozni a csak x64 illesztős megosztáshoz |
| 13 | LNXCL01: `00_kliens_lnxcl01.sh` | gépnév, 10.1.100.30, DNS, SSH |
| 14 | LNX01: `ansible/futtatas.sh` | szoftvertelepítés az LNXCL01-re |
| 15 | tesztek: `02_tesztek.ps1` | T101–T109 mindkét oldalon; az eredmény (PASS/FAIL darabszám) az összesítőbe és a kilépési kódba kerül |
| 16 | automatikus frissítés visszaengedése | csak sikeres futás után: Linuxon `linux\frissites_visszaengedes.sh` (időzítők vissza, `20auto-upgrades` = 1), Windowson a `NoAutoUpdate` törlése a DC01-ről és a GPO-ból; hibás futásnál a tiltás marad |

- Minden lépés és minden várakozás időkorlátos; várakozás közben legalább percenként haladási sor kerül a naplóba.
- Hiba esetén a további lépések kimaradnak, a napló tartalmazza a hibaüzenetet és a hiba helyét, a kilépési kód 1.
- A teljes konzolkimenet is fájlba kerül: `teszt_kimenetek\konzol<utótag>_<idő>.txt` (hibás kilépésnél is).
- Többször futtatható: ami kész, azt kihagyja (a 2. futás is 0-val tér vissza). Ha az előző futás EREDMÉNY-sor nélkül szakadt meg, az új futás ezt figyelmeztetésként kiírja.
- **Frissítési szabályzat:** a telepítés és a tesztek idejére az automatikus frissítés tiltva van (Ubuntu: a futó unattended-upgrade szabályos leállítása, az apt-daily időzítők maszkolva, `20auto-upgrades` = 0; Windows: `HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU\NoAutoUpdate` = 1, a kliensekre a „Chrome telepites” GPO-ból). A sikeres futás végén a 16. lépés visszaengedi; frissítést mi nem indítunk.
- **Vendégen belüli munkamappa:** a szkriptek a vendégekre a `C:\mestermunka-main` (Windows) és a `~/mestermunka-main` (Linux) mappába kerülnek; ez a vendégen belüli fix név, független attól, hogy a gazdagépen a projekt mappája `mestermunka` vagy `mestermunka-main`.
- **VM-indítás:** minden indítás előtt kemény RAM-ellenőrzés (szabad RAM ≥ a VM RAM-ja + tartalék: Teljes profilban 1024 MB, Kicsiben 512 MB – ezért írja a napló pl. a 3072 MB-os CL01-nél, hogy „kell: 4096 MB”; legfeljebb 3 perc várakozás, utána HIBA), utána ellenőrzi, hogy a VM tényleg fut. Tartós lapozás (2 mérésen át 5000 lap/s felett) figyelmeztetést ír a naplóba.
- **Befagyás-felismerés:** a VirtualBox a vendég életjelét (Guest Additions heartbeat) a `VBox.log`-ba írja.
  - Ha egy futó VM életjele 5 percig nem tér vissza, a várakozás megáll.
  - Ilyenkor képernyőkép készül (`teszt_kimenetek\BEFAGYAS_<VM>_<idő>.png`), és a futás HIBA-val (BEFAGYAS) ér véget.
  - A megálló vendég (a VM órája nem halad) VBox.log-ja csak a folytatáskor ír („TM: Giving up catch-up attempt at a N ns lag”): a futás alatt bármelyik legalább 300 s-os ilyen kiesés is BEFAGYAS.

## Tesztek (T101–T109)

Az indító 15. lépése automatikusan futtatja. Külön is indítható a gazdagépről:

    powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\02_tesztek.ps1

- **Előfeltételek:** fut-e a VM, van-e életjel, válaszol-e a guestcontrol és az SSH, aktívak-e a Linux-szolgáltatások.
  Ha valamelyik nem teljesül, nem FAIL-sorozat jön, hanem egyetlen `KORNYEZETI HIBA`, kilépési kód 2.
- **Windows-oldal** (VBoxManage guestcontrol, tartományi felhasználókkal is):
  - T101 AD-felhasználók és belépés a CL01-en (kovacs.anna);
  - T102 a CL01 DHCP-címe (split-scope: a DC01-től .100–.179 vagy a Keától .180–.199; a kimenet kiírja, melyik szerver adta) és a DC01 hatóköre;
  - T103 DNS (AD-zóna, nordtech.hu, PTR, külső név);
  - T104 IIS és Apache (http/https, 301 átirányítás);
  - T105 megosztási jogok, futásonként egyedi fájlnévvel és visszaolvasással (szabo.eva ír a Penzugy-be, kovacs.anna nem – a hibaüzenet a kimenetben);
  - T106 nyomtatás kovacs.anna nevében, egyedi jelölő szöveggel: a jelölőnek meg kell jelennie a DC01 `C:\Nyomtatas\nt-nyomtato.prn` fájljában, plusz 307-es esemény, üres sor;
  - T107 Windows Server Backup (21:00, MENTES kötet);
  - T108 Chrome a GPO-ból;
  - T109 frissítési szabályzat: `NoAutoUpdate` = 1 a DC01-en és a CL01-en a tesztek idején.
- **Linux-oldal:** a `forraskod\Linux\teszt_T101-T108.sh` az LNX01-en, a kliensoldali részek az LNXCL01-en.
  - T101 LDAP;
  - T102 Kea: DHCPDISCOVER az LNXCL01-ről (`nmap --script broadcast-dhcp-discover -e enp0s3`), a válaszok közül a „Server Identifier: 10.1.100.20” ajánlatot várja (split-scope: a DC01 is válaszolhat);
  - T103 BIND9;
  - T104 Apache;
  - T105 Samba (jó és rossz jelszó);
  - T106 CUPS-PDF: a PDF a beküldő felhasználó `~/PDF` mappájába kerül (`T106_<jelölő>-job_<n>.pdf`);
  - T107 mentés: lefuttatja a jobot, az archívumban LDIF-et vár;
  - T108 Ansible-csomagok;
  - T109 frissítési szabályzat: az apt-daily időzítők maszkolva és állnak, `20auto-upgrades` = 0 (LNX01, LNXCL01).
- **Kimenet:** `teszt_kimenetek\vegleges_windows_T101-T108.txt` és `vegleges_linux_T101-T108.txt` (a fájlnév történeti, a kimenet a T109-et is tartalmazza). A `-Utotag` megadásakor a fájlnév `vegleges<utótag>_...` alakú.
  - A fejléc tartalmazza az időbélyeget és a `forraskod` mappa SHA256-összesítőjét, vagyis a tesztelt szkriptverziót.
  - Minden ellenőrzésről PASS/FAIL sor készül.
- **Kilépési kód:** 0, ha minden PASS; 1, ha bármelyik FAIL.

## Paraméterek
| Paraméter | Alapérték | Megjegyzés |
|---|---|---|
| `-OvaMappa` | a projekt gyökérmappájának szülője | az OVA-k helye; a fájlnevek: `-OvaDC01`, `-OvaCL01`, `-OvaLNX01` |
| `-Cel` | `<a projekt gyökérmappájának meghajtója>:\VMs` | VM-ek, lemezek, ideiglenes fájlok |
| `-CsakEllenorzes`, `-NemTesztel` | – | csak előfeltétel-ellenőrzés; a 15. lépés (tesztek) kihagyása |
| `-Profil` | `Auto` | `Auto`: legalább 24 GB RAM-mal `Teljes`, alatta `Kicsi`; kézzel is megadható |
| `-Utotag`, `-BelsoHalo`, `-NatHalo`, `-NatCim`, `-SshPort`, `-NemAllitjaGepmappat` | üres, `NT-LAN`, `NT-NAT`, `10.0.3`, `2223` | próba-példány a működő gépek mellé (pl. `-Utotag -TESZT -Cel <meghajtó>:\VMs\teszt -BelsoHalo NT-LAN-TESZT -NatHalo NT-NAT-TESZT -NatCim 10.0.4 -SshPort 2233 -NemAllitjaGepmappat`) |
| `-WinJelszo`, `-ClHelyiJelszo`, `-LinuxJelszo` | a labor demó jelszavai | éles környezetben kötelező megadni |

## Erőforrások
**Teljes profil** (32 GB RAM / 6 processzormag): DC01 6144 MB, LNX01 4096, CL01 3072, LNXCL01 2048, mind 1 vCPU (összesen 4 vCPU); a négy VM egyszerre fut.
**Kicsi profil** (8 GB RAM): DC01 3072 MB, CL01 1536, LNX01 1536, LNXCL01 1024, mind 1 vCPU. Egyszerre csak egy pár fut, a többi gép áll: a Linux-gépek **mentett állapotban** (VirtualBox *savestate*, a RAM felszabadul, visszatöltéskor ugyanott folytatódik), a Windows-gépek **szabályosan leállítva** (mentett állapotból visszatöltve a guestcontrol nem működött: a vendég VBoxService-e „VERR_NOT_FOUND” hibával nem fogadta a munkamenetet; hidegindítás után kb. 1,5 perc alatt válaszol); egyszerre legfeljebb 3072 + 1536 = 4608 MB jut a VM-eknek.

| Fázis | Fut | Lépések |
|---|---|---|
| A – Windows-pár | DC01 + CL01 | 2, 3, 6, 8, 10, 11, 12, 12/b Windows-oldali tesztek, 12/c a pár leállítása |
| B – Linux-pár | LNX01 + LNXCL01 | 2/b, 4, 5 (klón), 7, 8/b, 9, 13, 14, 15 Linux-oldali tesztek, 15/b az LNXCL01 mentése |
| C – kereszt | DC01 + LNX01 | 15/c a DC01 indítása (óra-ellenőrzés), 15/d kereszt-ellenőrzés a szerverekről |
| D | sorban | 16: DC01 + GPO, az LNX01 mentése, CL01 indítása, a Windows-pár leállítása, LNX01 + LNXCL01 (visszatöltve), a végén a Windows-gépek leállítva, a Linux-gépek mentett állapotban |

- **Ami a másik oldal szerverét kéri** (Windows T103/T104: `www.nordtech.hu` a DC01 feltételes továbbítóján át, ill. az LNX01 Apache-ja; Linux T103: `intranet.nordtech.local` a BIND továbbításán át), az a páros fázisban nem bukik és nem PASS: `ATHELYEZVE` sort kap, és a kereszt-fázis PASS/FAIL sorai pótolják (DC01-ről: `www.nordtech.hu` feloldás + HTTPS 200 + http→301; LNX01-ről: `intranet.nordtech.local` feloldás + HTTPS 200; DHCP split-scope: mindkét hatókör aktív, a tartományok nem fednek át). Az összesítő a PASS / FAIL / ATHELYEZVE darabszámot írja ki; FAIL > 0 → kilépési kód 1. Kimenet: `vegleges<utótag>_kereszt_T101-T108.txt` is.
- **Mentett állapot buktatói:** a Windows-gépeket ezért nem mentjük, hanem leállítjuk (az órájuk indításkor helyes; a váltó és az indító ellenőrzi: legfeljebb 60 s eltérés, a Kerberos 5 percet tűr); az Ubuntu gépeken nincs Guest Additions, ezért az órát a váltó / az indító a gazdagép idejére állítja. A CL01 a frissítés-visszaengedést (GPO) a 16. lépésben kapja meg (gpupdate).
- **Bemutató:** `03_bemutato_valtas.ps1 -Mod Windows` (DC01 + CL01: tartomány, DHCP, IIS, megosztás, nyomtatás, GPO), `-Mod Linux` (LNX01 + LNXCL01: LDAP, Kea, BIND, Apache, Samba, CUPS, mentés, Ansible), `-Mod Kereszt` (DC01 + LNX01: a két oldal közti DNS és web), `-Mod Mentes` (minden áll). A váltó a futó Linux-gépeket menti (ellenőrzi, hogy *saved*), a futó Windows-gépeket szabályosan leállítja (ellenőrzi, hogy *poweroff*), a kértet RAM-ellenőrzéssel elindítja / visszatölti, megvárja, hogy válaszoljon, és kiírja, mi fut.
- **Korlát:** a Kicsi profilt a 32 GB-os fejlesztőgépen mértük (a VM-ekre jutó RAM-csúcs a naplóban); valódi 8 GB-os gépen nem futtattuk. A két oldal közti ellenőrzés a szerverekről megy (a kliensek a saját fázisukban a saját oldalt tesztelik).
Miért 1 vCPU: 2 vCPU-val Hyper-V (NEM) módban az LNX01 kernele TSC-eltérést mért a vCPU-k között („TSC warp”) és befagyott, a DC01 pedig háromszor, kb. 29, 16 és 14 percre megállt (VBox.log: „TM: Giving up catch-up attempt at a … ns lag”). 1 vCPU-val egyik sem jelentkezett.
A vCPU-k összege nem lépi túl a fizikai magok számát: Hyper-V (NEM) módban a túlfoglalás a vendégek lefagyásához vezetett.
