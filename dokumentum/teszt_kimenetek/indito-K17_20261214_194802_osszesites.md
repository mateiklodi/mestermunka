# Indító összesítés (20261214_194802)

| Lépés | Idő | Eredmény |
|---|---|---|
| 1. VM-ek létrehozása (00_vm_import) | 2 s | OK minden VM megvolt |
| 2. DC01-K17 indítása (A fázis: Windows-pár) | 20 s | OK  |
| 3. DC01-K17 vendég-előkészítés (Guest Additions) | 15 s | OK GA rendben (7.1.16) |
| 6. Szkriptek bemásolása: DC01-K17 | 26 s | OK windows + adatbazis |
| 8. Telepítés indítása: DC01-K17 00_telepites_mind | 22 s | OK DC01-K17 00_telepites_mind elindult |
| 10. DC01-K17 00_telepites_mind befejezése | 107 s | OK KESZ |
| 11. CL01-K17 indítása, 07_cl01_join | 383 s | OK CL01 a nordtech.local tagja |
| 12. CL01-K17 Chrome a GPO-ból, nyomtató | 69 s | OK chrome.exe megvan, NT-Nyomtato beállítva |
| 12/b. Tesztek: Windows-oldal (DC01-K17 + CL01-K17) | 340 s | OK 14 PASS / 0 FAIL, ATHELYEZVE: 2 – vegleges-K17_windows_T101-T108.txt |
| 12/c. Windows-pár leállítása | 387 s | OK CL01-K17 leállítva (15 s), DC01-K17 leállítva (343 s) – szabad RAM: 19285 MB |
| 2/b. LNX01-K17 indítása (B fázis: Linux-pár) | 7 s | OK  |
| 4. LNX01-K17 vendég-előkészítés (SSH) | 743 s | OK SSH telepítve (1. próba) |
| 5. LNXCL01-K17 klón (ha hiányzik) | 48 s | OK klón létrehozva |
| 7. Szkriptek bemásolása: LNX01-K17 | 6 s | OK linux + adatbazis |
| 8/b. Telepítés indítása: LNX01-K17 00_mind.sh | 2 s | OK mkdir -p /var/log/nordtech && n=$(cat /var/log/nordtech/allapot.txt 2>/dev/null / wc -l) && echo $n > /var/log/nordtech/indito_kezdet.txt && cd /home/rendszergazda/mestermunka-main/forraskod/linux && { nohup setsid bash 00_mind.sh > /var/log/nordtech/indito_00_mind.log 2>&1 < /dev/null & } && echo inditva 00_mind.sh elindult |
| 9. LNX01-K17 00_mind.sh befejezése | 235 s | OK mind KESZ |
| 13. LNXCL01-K17 indítása, 00_kliens_lnxcl01.sh | 57 s | HIBA: LNXCL01-K17 00_kliens_lnxcl01.sh – Rc=1: 2026-12-14 20:29:00  elakadás elleni háló beállítva (softlockup -> újraindulás) / 2026-12-14 20:29:01  gépnév: lnxcl01 / System.Management.Automation.RemoteException / ** (generate:1210): WARNING **: 20:29:02.678: Permissions for /etc/netplan/01-network-manager-all.yaml are too open. Netplan configuration should NOT be accessible by others. / System.Management.Automation.RemoteException / ** (process:1194): WARNING **: 20:29:04.627: Permissions for /etc/netplan/01-network-manager-all.yaml are too open. Netplan configuration should NOT be accessible by others. / System.Management.Automation.RemoteException / ** (process:1194): WARNING **: 20:29:05.586: Permissions for /etc/netplan/01-network-manager-all.yaml are too open. Netplan configuration should NOT be accessible by others. / System.Management.Automation.RemoteException / ** (process:1194): WARNING **: 20:29:05.586: Permissions for /etc/netplan/01-network-manager-all.yaml are too open. Netplan configuration should NOT be accessible by others. / 2026-12-14 20:29:08  HIBA: a 10.1.100.30 cím nem állt be (enp0s3) |
| 14. Ansible (LNX01-K17 -> LNXCL01-K17) | - | KIMARADT |
| 15. Tesztek: Linux-oldal (LNX01-K17 + LNXCL01-K17) | - | KIMARADT |
| 15/b. LNXCL01-K17 mentett állapotba | - | KIMARADT |
| 15/c. Kereszt-fázis: DC01-K17 visszatöltése (LNX01-K17 fut) | - | KIMARADT |
| 15/d. Tesztek: kereszt-ellenőrzés a szerverekről (DC01-K17 + LNX01-K17) | - | KIMARADT |
| 16. Automatikus frissítés visszaengedése (Linux + Windows) | - | KIMARADT |

Elakadás-feloldás (pause/resume, valóban álló gép): 1 esemény, ebből utána haladt: 1
Naplóból kimaradt sorok (fájlzár): 0
