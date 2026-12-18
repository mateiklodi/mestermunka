# Teszt-kimenetek

A telepítő (`01_telepites_indito.ps1`) és a szervertesztek (`02_tesztek.ps1`) nyers kimenetei. Az értékelésük a
`dokumentum/tesztelesi_dokumentacio.pdf` 3–5. fejezetében van.

| Fájl | Tartalom |
|------|----------|
| `vegleges_windows_T101-T108.txt`, `vegleges_linux_T101-T108.txt` | a végleges tesztfutás (2026. 12. 18.): 37 PASS, 0 FAIL |
| `vegleges-TESZT_*` | 4 gépes friss import tesztjei (2026. 12. 13.) |
| `vegleges-KICSI_*`, `vegleges-K17_*` | a 8 GB-os páros menetek tesztjei |
| `indito*.log`, `indito*_osszesites.md` | az indító naplói és lépésenkénti összesítői |
| `indito_20261218_182223_osszesites.md` | az a futás, amelyben az Ansible-lépés hibával megállt (H059) |
| `ansible_jelszoatadas_H059.txt` | a H059 hiba mérése és a javítás igazolása |
| `bemutato_valtas_proba_KICSI.txt` | a bemutató-váltó próbája |
| `hordozhato_*.log` | az előfeltétel-ellenőrzés más mappanévvel, jó és rossz OVA-mappával |
| `cl_boot_proba_k16.md`, `eloproba_k16.md` | a CL01 indulási megállásának vizsgálata (H042) |

A fájlnevekben a `T101-T108` történeti, a kimenet a T109-et is tartalmazza.
