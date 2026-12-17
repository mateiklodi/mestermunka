#!/bin/bash
# frissites_visszaengedes.sh – a telepítés és a tesztek idejére tiltott automatikus frissítés visszaengedése
# NordTech Kft. vizsgaremek. Az indító (01_telepites_indito.ps1, 16. lépés) futtatja sudo-val, a sikeres tesztek után,
# az LNX01-en és az LNXCL01-en. Frissítést NEM indít: a rendszer a saját ütemezése szerint frissülhet utána.
set -u
systemctl unmask apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1
systemctl enable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1
systemctl enable unattended-upgrades.service >/dev/null 2>&1 || true   # szándékos: minimál telepítésen hiányozhat
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > /etc/apt/apt.conf.d/20auto-upgrades
e=$(systemctl is-enabled apt-daily-upgrade.timer 2>&1); a=$(systemctl is-active apt-daily-upgrade.timer 2>&1)
if [[ $e == enabled && $a == active ]] && grep -q 'Unattended-Upgrade "1"' /etc/apt/apt.conf.d/20auto-upgrades; then
    echo "FRISSITES_OK $(hostname): apt-daily-upgrade.timer $e/$a, 20auto-upgrades = 1"; exit 0
fi
echo "HIBA $(hostname): apt-daily-upgrade.timer $e/$a, 20auto-upgrades: $(tr '\n' ' ' < /etc/apt/apt.conf.d/20auto-upgrades)"; exit 1
