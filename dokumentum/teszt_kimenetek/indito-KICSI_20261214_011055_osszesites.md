# Indító összesítés (20261214_011055)

| Lépés | Idő | Eredmény |
|---|---|---|
| 1. VM-ek létrehozása (00_vm_import) | 244 s | OK importálva: DC01-KICSI, CL01-KICSI, LNX01-KICSI |
| 2. DC01-KICSI indítása (A fázis: Windows-pár) | 7 s | OK  |
| 3. DC01-KICSI vendég-előkészítés (Guest Additions) | 558 s | OK Guest Additions telepítve (1. próba) |
| 6. Szkriptek bemásolása: DC01-KICSI | 23 s | OK windows + adatbazis |
| 8. Telepítés indítása: DC01-KICSI 00_telepites_mind | 15 s | OK DC01-KICSI 00_telepites_mind elindult |
| 10. DC01-KICSI 00_telepites_mind befejezése | 1045 s | OK KESZ |
| 11. CL01-KICSI indítása, 07_cl01_join | 276 s | OK CL01 a nordtech.local tagja |
| 12. CL01-KICSI Chrome a GPO-ból, nyomtató | 351 s | OK chrome.exe megvan, NT-Nyomtato beállítva |
| 12/b. Tesztek: Windows-oldal (DC01-KICSI + CL01-KICSI) | 280 s | OK 14 PASS / 0 FAIL, ATHELYEZVE: 2 – vegleges-KICSI_windows_T101-T108.txt |
| 12/c. Windows-pár mentett állapotba | 24 s | OK CL01-KICSI mentve, DC01-KICSI mentve – szabad RAM: 19387 MB |
| 2/b. LNX01-KICSI indítása (B fázis: Linux-pár) | 8 s | OK  |
| 4. LNX01-KICSI vendég-előkészítés (SSH) | 393 s | OK SSH telepítve (1. próba) |
| 5. LNXCL01-KICSI klón (ha hiányzik) | 46 s | OK klón létrehozva |
| 7. Szkriptek bemásolása: LNX01-KICSI | 5 s | OK linux + adatbazis |
| 8/b. Telepítés indítása: LNX01-KICSI 00_mind.sh | 2 s | OK mkdir -p /var/log/nordtech && n=$(cat /var/log/nordtech/allapot.txt 2>/dev/null / wc -l) && echo $n > /var/log/nordtech/indito_kezdet.txt && cd /home/rendszergazda/mestermunka-main/forraskod/linux && { nohup setsid bash 00_mind.sh > /var/log/nordtech/indito_00_mind.log 2>&1 < /dev/null & } && echo inditva 00_mind.sh elindult |
| 9. LNX01-KICSI 00_mind.sh befejezése | 237 s | OK mind KESZ |
| 13. LNXCL01-KICSI indítása, 00_kliens_lnxcl01.sh | 86 s | OK 2026-12-14 02:10:56  KÉSZ: lnxcl01 (10.1.100.30), SSH fut. Következő: az LNX01-en  bash ansible/futtatas.sh |
| 14. Ansible (LNX01-KICSI -> LNXCL01-KICSI) | 166 s | OK lnxcl01                    : ok=5    changed=1    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0 |
| 15. Tesztek: Linux-oldal (LNX01-KICSI + LNXCL01-KICSI) | 17 s | OK 22 PASS / 0 FAIL, ATHELYEZVE: 1 – vegleges-KICSI_linux_T101-T108.txt |
| 15/b. LNXCL01-KICSI mentett állapotba | 4 s | OK LNXCL01-KICSI mentve – szabad RAM: 19040 MB |
| 15/c. Kereszt-fázis: DC01-KICSI visszatöltése (LNX01-KICSI fut) | 616 s | HIBA: időtúllépés (600 s): DC01-KICSI guestcontrol (visszatöltés után) |
| 15/d. Tesztek: kereszt-ellenőrzés a szerverekről (DC01-KICSI + LNX01-KICSI) | - | KIMARADT |
| 16. Automatikus frissítés visszaengedése (Linux + Windows) | - | KIMARADT |
