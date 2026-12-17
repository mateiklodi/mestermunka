# Indító összesítés (20261214_210828)

| Lépés | Idő | Eredmény |
|---|---|---|
| 1. VM-ek létrehozása (00_vm_import) | 3 s | OK minden VM megvolt |
| 2. DC01 és LNX01 indítása | 14 s | OK  |
| 3. DC01 vendég-előkészítés (Guest Additions) | 237 s | OK GA igazítva: 7.1.6 -> 7.1.16 (GA 7.1.6 -> 7.1.16; GA exit 0) |
| 4. LNX01 vendég-előkészítés (SSH) | 7 s | OK SSH már működik |
| 5. LNXCL01 klón (ha hiányzik) | 0 s | OK megvolt |
| 6. Szkriptek bemásolása: DC01 | 13 s | OK windows + adatbazis |
| 7. Szkriptek bemásolása: LNX01 | 4 s | OK linux + adatbazis |
| 8. Telepítés indítása: DC01 00_telepites_mind + LNX01 00_mind.sh | 4 s | OK mindkettő elindult |
| 9. LNX01 00_mind.sh befejezése | 121 s | OK mind KESZ |
| 10. DC01 00_telepites_mind befejezése | 11 s | OK KESZ |
| 11. CL01 indítása, 07_cl01_join | 640 s | OK CL01 a nordtech.local tagja |
| 12. CL01 Chrome a GPO-ból, nyomtató | 100 s | OK chrome.exe megvan, NT-Nyomtato beállítva |
| 13. LNXCL01 indítása, 00_kliens_lnxcl01.sh | 82 s | OK 2026-12-14 21:29:07  KÉSZ: lnxcl01 (10.1.100.30), SSH fut. Következő: az LNX01-en  bash ansible/futtatas.sh |
| 14. Ansible (LNX01 -> LNXCL01) | 65 s | OK lnxcl01                    : ok=5    changed=1    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0 |
| 15. Tesztek: T101–T109 (02_tesztek.ps1) | 322 s | OK 37 PASS / 0 FAIL – vegleges_windows_T101-T108.txt, vegleges_linux_T101-T108.txt |
| 16. Automatikus frissítés visszaengedése (Linux + Windows) | 67 s | OK LNX01 OK, LNXCL01 OK, DC01 + GPO OK, CL01 OK (gpupdate) |

Elakadás-feloldás (pause/resume, valóban álló gép): 0 esemény, ebből utána haladt: 0
Naplóból kimaradt sorok (fájlzár): 0
