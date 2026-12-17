# CL01 bootfagyás-reprodukció (CL01-K16, VirtualBox 7.1.16, Hyper-V/NEM)

| Konfig | Ciklus | Eredmény | Indulás→guestcontrol (s) | Leállás (s) | rirr=1 (azonnal → 30 s) | CPU (azonnal → 30 s) | GIM / ITR |
|---|---|---|---|---|---|---|---|
| K0 | 1 | IDŐTÚLLÉPÉS (leállítás) | 160 | 407 | - | - | Minimal / E1000#0: Chip=82545EM LinkUpDelay=5000ms EthernetCRC=on GSO=enabled Itr=disabled ItrRx=enabled TID=disabled R0=disabled RC=disabled |

## Gyors ciklus (visszaállás 'tiszta' → hideg indítás → 45 s → újraindítás → poweroff), 17:30

| Konfig | Ciklus | Eredmény | Hideg indítás (s) | Újraindulás (s) | rirr=1 (gyanú → +120 s) | CPU (gyanú → +120 s) | Néma óta (s) | GIM / ITR |
|---|---|---|---|---|---|---|---|---|
| K0 | 1 | IDŐTÚLLÉPÉS (újraindulás, 600 s) | 110 | 625 | - | - | - | Minimal / Itr=disabled |
| K0 | 1 | ÉRVÉNYTELEN – a próba hibája: az újraindítás-kérés nem jutott el a vendégig (javítva, a mérés újraindul) | | | | | | |

## Gyors ciklus (visszaállás 'tiszta' → hideg indítás → 45 s → újraindítás → poweroff), 17:44

| Konfig | Ciklus | Eredmény | Hideg indítás (s) | Újraindulás (s) | rirr=1 (gyanú → +120 s) | CPU (gyanú → +120 s) | Néma óta (s) | GIM / ITR |
|---|---|---|---|---|---|---|---|---|
| K0 | 1 | ÉRVÉNYTELEN – a próba hibája: a közvetlen shutdown.exe-hívás nem hatott (javítva: cmd /c), a mérés újraindul | | | | | | |

## Gyors ciklus (visszaállás 'tiszta' → hideg indítás → 45 s → újraindítás → poweroff), 17:49

| Konfig | Ciklus | Eredmény | Hideg indítás (s) | Újraindulás (s) | rirr=1 (gyanú → +120 s) | CPU (gyanú → +120 s) | Néma óta (s) | GIM / ITR |
|---|---|---|---|---|---|---|---|---|
| K0 | 1 | OK | 108 | 101 | - | - | - | Minimal / Itr=disabled |
| K0 | 2 | OK | 107 | 93 | - | - | - | Minimal / Itr=disabled |
| K0 | 3 | OK | 100 | 100 | - | - | - | Minimal / Itr=disabled |
| K0 | 4 | OK | 122 | 123 | - | - | - | Minimal / Itr=disabled |
| K0 | 5 | OK | 111 | 96 | - | - | - | Minimal / Itr=disabled |
| K0 | 6 | OK | 109 | 88 | - | - | - | Minimal / Itr=disabled |
| **K0** | **össz.** | **6 OK / 0 fagyás / 6 ciklus** | | | | | | |
| K3 | – | NEM FUTOTT: leállítva a K0 6/6 (0 fagyás) eredménye után (felhasználói döntés: gyorsítás) | | | | | | |
