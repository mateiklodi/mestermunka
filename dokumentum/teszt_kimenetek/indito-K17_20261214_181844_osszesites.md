# Indító összesítés (20261214_181844)

| Lépés | Idő | Eredmény |
|---|---|---|
| 1. VM-ek létrehozása (00_vm_import) | 261 s | OK importálva: DC01-K17, CL01-K17, LNX01-K17 |
| 2. DC01-K17 indítása (A fázis: Windows-pár) | 8 s | OK  |
| 3. DC01-K17 vendég-előkészítés (Guest Additions) | 557 s | OK Guest Additions telepítve (1. próba) |
| 6. Szkriptek bemásolása: DC01-K17 | 33 s | OK windows + adatbazis |
| 8. Telepítés indítása: DC01-K17 00_telepites_mind | 16 s | OK DC01-K17 00_telepites_mind elindult |
| 10. DC01-K17 00_telepites_mind befejezése | 1618 s | OK KESZ |
| 11. CL01-K17 indítása, 07_cl01_join | 859 s | OK CL01 a nordtech.local tagja |
| 12. CL01-K17 Chrome a GPO-ból, nyomtató | 278 s | OK chrome.exe megvan, NT-Nyomtato beállítva |
| 12/b. Tesztek: Windows-oldal (DC01-K17 + CL01-K17) | 929 s | HIBA: tesztek (Windows): 13 PASS / 1 FAIL, kilépési kód 1 (részletek: D:\mestermunka-main\teszt_kimenetek\vegleges-K17_*_T101-T108.txt) |
| 12/c. Windows-pár leállítása | - | KIMARADT |
| 2/b. LNX01-K17 indítása (B fázis: Linux-pár) | - | KIMARADT |
| 4. LNX01-K17 vendég-előkészítés (SSH) | - | KIMARADT |
| 5. LNXCL01-K17 klón (ha hiányzik) | - | KIMARADT |
| 7. Szkriptek bemásolása: LNX01-K17 | - | KIMARADT |
| 8/b. Telepítés indítása: LNX01-K17 00_mind.sh | - | KIMARADT |
| 9. LNX01-K17 00_mind.sh befejezése | - | KIMARADT |
| 13. LNXCL01-K17 indítása, 00_kliens_lnxcl01.sh | - | KIMARADT |
| 14. Ansible (LNX01-K17 -> LNXCL01-K17) | - | KIMARADT |
| 15. Tesztek: Linux-oldal (LNX01-K17 + LNXCL01-K17) | - | KIMARADT |
| 15/b. LNXCL01-K17 mentett állapotba | - | KIMARADT |
| 15/c. Kereszt-fázis: DC01-K17 visszatöltése (LNX01-K17 fut) | - | KIMARADT |
| 15/d. Tesztek: kereszt-ellenőrzés a szerverekről (DC01-K17 + LNX01-K17) | - | KIMARADT |
| 16. Automatikus frissítés visszaengedése (Linux + Windows) | - | KIMARADT |

Elakadás-feloldás (pause/resume, valóban álló gép): 0 esemény, ebből utána haladt: 0
Naplóból kimaradt sorok (fájlzár): 0
