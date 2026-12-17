# Indító összesítés (20261214_203121)

| Lépés | Idő | Eredmény |
|---|---|---|
| 1. VM-ek létrehozása (00_vm_import) | 3 s | OK minden VM megvolt |
| 2. DC01-K17 indítása (A fázis: Windows-pár) | 7 s | OK  |
| 3. DC01-K17 vendég-előkészítés (Guest Additions) | 90 s | OK GA rendben (7.1.16) |
| 6. Szkriptek bemásolása: DC01-K17 | 15 s | OK windows + adatbazis |
| 8. Telepítés indítása: DC01-K17 00_telepites_mind | 8 s | OK DC01-K17 00_telepites_mind elindult |
| 10. DC01-K17 00_telepites_mind befejezése | 73 s | OK KESZ |
| 11. CL01-K17 indítása, 07_cl01_join | 386 s | OK CL01 a nordtech.local tagja |
| 12. CL01-K17 Chrome a GPO-ból, nyomtató | 57 s | OK chrome.exe megvan, NT-Nyomtato beállítva |
| 12/b. Tesztek: Windows-oldal (DC01-K17 + CL01-K17) | 320 s | OK 14 PASS / 0 FAIL, ATHELYEZVE: 2 – vegleges-K17_windows_T101-T108.txt |
| 12/c. Windows-pár leállítása | 86 s | OK CL01-K17 leállítva (20 s), DC01-K17 leállítva (10 s) – szabad RAM: 19033 MB |
| 2/b. LNX01-K17 indítása (B fázis: Linux-pár) | 19 s | OK  |
| 4. LNX01-K17 vendég-előkészítés (SSH) | 6 s | OK SSH már működik |
| 5. LNXCL01-K17 klón (ha hiányzik) | 0 s | OK megvolt |
| 7. Szkriptek bemásolása: LNX01-K17 | 3 s | OK linux + adatbazis |
| 8/b. Telepítés indítása: LNX01-K17 00_mind.sh | 1 s | OK mkdir -p /var/log/nordtech && n=$(cat /var/log/nordtech/allapot.txt 2>/dev/null / wc -l) && echo $n > /var/log/nordtech/indito_kezdet.txt && cd /home/rendszergazda/mestermunka-main/forraskod/linux && { nohup setsid bash 00_mind.sh > /var/log/nordtech/indito_00_mind.log 2>&1 < /dev/null & } && echo inditva 00_mind.sh elindult |
| 9. LNX01-K17 00_mind.sh befejezése | 94 s | OK mind KESZ |
| 13. LNXCL01-K17 indítása, 00_kliens_lnxcl01.sh | 55 s | OK 2026-12-14 20:51:55  KÉSZ: lnxcl01 (10.1.100.30), SSH fut. Következő: az LNX01-en  bash ansible/futtatas.sh |
| 14. Ansible (LNX01-K17 -> LNXCL01-K17) | 157 s | OK lnxcl01                    : ok=5    changed=1    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0 |
| 15. Tesztek: Linux-oldal (LNX01-K17 + LNXCL01-K17) | 20 s | OK 22 PASS / 0 FAIL, ATHELYEZVE: 1 – vegleges-K17_linux_T101-T108.txt |
| 15/b. LNXCL01-K17 mentett állapotba | 5 s | OK LNXCL01-K17 mentve – szabad RAM: 16692 MB |
| 15/c. Kereszt-fázis: DC01-K17 visszatöltése (LNX01-K17 fut) | 121 s | OK DC01-K17 órája rendben (eltérés: 4 s) |
| 15/d. Tesztek: kereszt-ellenőrzés a szerverekről (DC01-K17 + LNX01-K17) | 42 s | OK 5 PASS / 0 FAIL (kereszt) – összesen: 41 PASS / 0 FAIL, áthelyezve: 3 (a kereszt-fázis pótolta) – vegleges-K17_kereszt_T101-T108.txt |
| 16. Automatikus frissítés visszaengedése (Linux + Windows) | 507 s | OK DC01 + GPO OK, LNX01-K17 mentve, CL01 OK (gpupdate), CL01-K17 leállítva (15 s), DC01-K17 leállítva (106 s), LNX01-K17 OK, LNXCL01-K17 OK, LNX01-K17 mentve, LNXCL01-K17 mentve – LASSÚ (a várt idő kétszerese felett) |

Elakadás-feloldás (pause/resume, valóban álló gép): 0 esemény, ebből utána haladt: 0
Naplóból kimaradt sorok (fájlzár): 0
