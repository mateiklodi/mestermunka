# Indító összesítés (20261213_154444)

| Lépés | Idő | Eredmény |
|---|---|---|
| 1. VM-ek létrehozása (00_vm_import) | 248 s | OK importálva: DC01-TESZT, CL01-TESZT, LNX01-TESZT |
| 2. DC01-TESZT és LNX01-TESZT indítása | 17 s | OK  |
| 3. DC01-TESZT vendég-előkészítés (Guest Additions) | 488 s | OK Guest Additions telepítve (1. próba) |
| 4. LNX01-TESZT vendég-előkészítés (SSH) | 397 s | OK SSH telepítve (1. próba) |
| 5. LNXCL01-TESZT klón (ha hiányzik) | 57 s | OK klón létrehozva |
| 6. Szkriptek bemásolása: DC01-TESZT | 27 s | OK windows + adatbazis |
| 7. Szkriptek bemásolása: LNX01-TESZT | 5 s | OK linux + adatbazis |
| 8. Telepítés indítása: DC01-TESZT 00_telepites_mind + LNX01-TESZT 00_mind.sh | 17 s | OK mindkettő elindult |
| 9. LNX01-TESZT 00_mind.sh befejezése | 416 s | OK mind KESZ |
| 10. DC01-TESZT 00_telepites_mind befejezése | 724 s | OK KESZ |
| 11. CL01-TESZT indítása, 07_cl01_join | 305 s | OK CL01 a nordtech.local tagja |
| 12. CL01-TESZT Chrome a GPO-ból, nyomtató | 258 s | OK chrome.exe megvan, NT-Nyomtato beállítva |
| 13. LNXCL01-TESZT indítása, 00_kliens_lnxcl01.sh | 127 s | OK 2026-12-13 16:36:12  KÉSZ: lnxcl01 (10.1.100.30), SSH fut. Következő: az LNX01-en  bash ansible/futtatas.sh |
| 14. Ansible (LNX01-TESZT -> LNXCL01-TESZT) | 260 s | OK lnxcl01                    : ok=5    changed=1    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0 |
| 15. Tesztek: T101–T108 (02_tesztek.ps1) | 630 s | OK 37 PASS / 0 FAIL – vegleges-TESZT_windows_T101-T108.txt, vegleges-TESZT_linux_T101-T108.txt |
| 16. Automatikus frissítés visszaengedése (Linux + Windows) | 67 s | OK LNX01-TESZT OK, LNXCL01-TESZT OK, DC01 + GPO OK, CL01 OK (gpupdate) |
