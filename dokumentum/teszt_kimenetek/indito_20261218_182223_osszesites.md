# Indító összesítés (20261218_182223)

| Lépés | Idő | Eredmény |
|---|---|---|
| 1. VM-ek létrehozása (00_vm_import) | 6 s | OK minden VM megvolt |
| 2. DC01 és LNX01 indítása | 20 s | OK  |
| 3. DC01 vendég-előkészítés (Guest Additions) | 157 s | OK GA rendben (7.1.16) |
| 4. LNX01 vendég-előkészítés (SSH) | 10 s | OK SSH már működik |
| 5. LNXCL01 klón (ha hiányzik) | 0 s | OK megvolt |
| 6. Szkriptek bemásolása: DC01 | 12 s | OK windows + adatbazis |
| 7. Szkriptek bemásolása: LNX01 | 7 s | OK linux + adatbazis |
| 8. Telepítés indítása: DC01 00_telepites_mind + LNX01 00_mind.sh | 8 s | OK mindkettő elindult |
| 9. LNX01 00_mind.sh befejezése | 193 s | OK mind KESZ |
| 10. DC01 00_telepites_mind befejezése | 13 s | OK KESZ |
| 11. CL01 indítása, 07_cl01_join | 1097 s | OK CL01 a nordtech.local tagja |
| 12. CL01 Chrome a GPO-ból, nyomtató | 88 s | OK chrome.exe megvan, NT-Nyomtato beállítva |
| 13. LNXCL01 indítása, 00_kliens_lnxcl01.sh | 128 s | OK 2026-12-18 18:51:23  KÉSZ: lnxcl01 (10.1.100.30), SSH fut. Következő: az LNX01-en  bash ansible/futtatas.sh |
| 14. Ansible (LNX01 -> LNXCL01) | 17 s | HIBA: LNX01 ansible/futtatas.sh – Rc=2: lnxcl01 / SUCCESS => { / "ansible_facts": { / "discovered_interpreter_python": "/usr/bin/python3" / }, / "changed": false, / "ping": "pong" / } / PLAY [NordTech Linux kliens szoftvertelepítés] ********************************* / TASK [Gathering Facts] ********************************************************* / fatal: [lnxcl01]: FAILED! => {"msg": "Incorrect sudo password"} / PLAY RECAP ********************************************************************* / lnxcl01                    : ok=0    changed=0    unreachable=0    failed=1    skipped=0    rescued=0    ignored=0 |
| 15. Tesztek: T101–T109 (02_tesztek.ps1) | - | KIMARADT |
| 16. Automatikus frissítés visszaengedése (Linux + Windows) | - | KIMARADT |

Elakadás-feloldás (pause/resume, valóban álló gép): 0 esemény, ebből utána haladt: 0
Naplóból kimaradt sorok (fájlzár): 0
