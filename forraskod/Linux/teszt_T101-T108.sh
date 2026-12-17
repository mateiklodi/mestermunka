#!/usr/bin/env bash
# =============================================================================
# teszt_T101-T108.sh – A Linux-oldal (LNX01 + LNXCL01) T101–T108 tesztjei, ítélettel
# Futtatás az LNX01-en, a saját felhasználóval (NEM sudo):  bash teszt_T101-T108.sh
#   (a sudo-jelszó a JELSZO változóból jön, alapértelmezés: labor demó jelszó)
# Minden teszt egy „PASS” vagy „FAIL” sort ad; ha bármelyik FAIL, a kilépési kód 1.
# A kliens-oldali ellenőrzések az LNXCL01-en (10.1.100.30) futnak, SSH-n át.
# =============================================================================
set -uo pipefail
# LNX01 / LNXCL01 sudo-jelszó: a JELSZO változóból, vagy a szabványos bemenet első sorából, különben a labor demó jelszó
# (a Windows-csőből érkező sor végén CR, elején esetleg BOM lehet: csak a nyomtatható karakterek maradnak)
if [[ -z "${JELSZO:-}" ]] && [[ ! -t 0 ]] && IFS= read -r -t 5 JELSZO; then JELSZO=$(printf '%s' "${JELSZO}" | LC_ALL=C tr -cd '[:print:]'); fi
JELSZO="${JELSZO:-Ab12345!}"
FELH_JELSZO="${FELH_JELSZO:-Nordtech2026!}"   # adatbazis/users.csv
SMB_JELSZO="${SMB_JELSZO:-Jelszo123!}"        # 05_samba_cups.sh: nordtech.felh
SRV=10.1.100.20; DC=10.1.100.10; KLIENS=10.1.100.30
CL="ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 rendszergazda@${KLIENS}"
HIBAK=0; ATH=0
sudo_() { printf '%s\n' "${JELSZO}" | sudo -S -p '' "$@"; }
fejlec() { echo; echo "================ $1 ================"; echo "# $(date '+%F %T')  ($(hostname))"; }
# ell <leírás> <parancs>: lefuttatja, kiírja a kimenetet, és a parancs kilépési kódja alapján PASS/FAIL
ell() {
    local leiras="$1"; shift
    local ki rc
    ki=$(timeout "${ELL_MP:-120}" bash -c "$*" 2>&1); rc=$?
    printf '%s\n' "${ki}" | sed 's/^/    /' | head -n 25
    if [[ ${rc} -eq 0 ]]; then echo "PASS  ${leiras}"; else echo "FAIL  ${leiras} (kód: ${rc})"; HIBAK=$((HIBAK + 1)); fi
}
export -f sudo_; export JELSZO
# előfeltétel: a sudo-jelszó helyes (különben minden sudo-s ellenőrzés hamisan bukna)
if ! printf '%s\n' "${JELSZO}" | sudo -S -k -p '' true 2>/dev/null; then echo "KORNYEZETI HIBA: a sudo-jelszó hibás (hossz: ${#JELSZO})"; exit 2; fi

fejlec "T101 Címtár (OpenLDAP) – LNXCL01-ről"
ell "legalább 6 felhasználó az LDAP-ban" \
    "${CL} 'ldapsearch -x -LLL -H ldap://${SRV} -b ou=People,dc=nordtech,dc=hu \"(objectClass=posixAccount)\" uid' | grep -c '^uid:' | tee /dev/stderr | awk '{exit !(\$1>=6)}'"
ell "kovacs.anna hitelesítése (ldapwhoami)" \
    "${CL} \"ldapwhoami -x -H ldap://${SRV} -D uid=kovacs.anna,ou=People,dc=nordtech,dc=hu -w '${FELH_JELSZO}'\" | grep -q 'uid=kovacs.anna'"

fejlec "T102 DHCP (Kea, split-scope .180–.199)"
ell "kea-dhcp4-server fut" "sudo_ systemctl is-active kea-dhcp4-server"
ell "a Kea tartománya 10.1.100.180–199" "sudo_ grep -q '10.1.100.180 - 10.1.100.199' /etc/kea/kea-dhcp4.conf"
# Split-scope: a DISCOVER-re mindkét szerver válaszol, de az nmap broadcast-dhcp-discover csak az elsőként érkező
# ajánlatot írja ki – ezért legfeljebb 6 DISCOVER, és PASS, ha valamelyikben a Kea (Server Identifier 10.1.100.20) ajánl.
ELL_MP=700 ell "DHCPOFFER a 10.1.100.20-tól (Kea; legfeljebb 6 DISCOVER az LNXCL01-ről)" \
    "${CL} \"command -v nmap >/dev/null || { echo 'KORNYEZETI HIBA: nincs nmap az LNXCL01-en (00_kliens_lnxcl01.sh telepíti)'; exit 2; }; for i in 1 2 3 4 5 6; do echo \\\"DISCOVER \\\$i:\\\"; printf '%s\n' '${JELSZO}' | sudo -S -p '' nmap --script broadcast-dhcp-discover --script-args broadcast-dhcp-discover.timeout=5 -e enp0s3 2>/dev/null | grep -E 'Server Identifier|IP Offered' | tee /tmp/t102.txt; grep -q 'Server Identifier: ${SRV}' /tmp/t102.txt && exit 0; done; exit 1\""

fejlec "T103 DNS (BIND9)"
ell "www.nordtech.hu -> ${SRV}" "dig +short @${SRV} www.nordtech.hu | tee /dev/stderr | grep -qx '${SRV}'"
# Kicsi profil (páronkénti futás, KERESZT_KULON=1): a DC01 ilyenkor mentett állapotban van, ezt a kereszt-fázis ellenőrzi
if [[ -n "${KERESZT_KULON:-}" ]]; then
    echo "ATHELYEZVE  T103 intranet.nordtech.local -> ${DC} (továbbítás a DC01-re) – a kereszt-fázisban ellenőrizve (a szerverekről)"; ATH=$((ATH + 1))
else
    ell "intranet.nordtech.local -> ${DC} (továbbítás a DC01-re)" "dig +short @${SRV} intranet.nordtech.local | tee /dev/stderr | grep -qx '${DC}'"
fi
ell "fordított keresés ${SRV}" "dig +short @${SRV} -x ${SRV} | tee /dev/stderr | grep -q 'nordtech.hu'"
ell "külső név (ubuntu.com) feloldása" "dig +short @${SRV} ubuntu.com | tee /dev/stderr | grep -qE '^[0-9.]+$'"

fejlec "T104 HTTP/HTTPS (Apache) – LNXCL01-ről"
ell "http -> 301 átirányítás https-re" "${CL} 'curl -s -o /dev/null -w \"%{http_code} %{redirect_url}\" http://${SRV}/' | tee /dev/stderr | grep -q '^301 https://'"
ell "https -> 200 és NordTech oldal" "${CL} 'curl -sk https://${SRV}/' | grep -o '<title>.*</title>' | tee /dev/stderr | grep -qi 'nordtech'"

fejlec "T105 Fájlmegosztás (Samba //${SRV}/kozos) – LNXCL01-ről"
ell "feltöltés helyes jelszóval" "${CL} \"echo teszt-\$(date +%T) > /tmp/t105.txt; smbclient //${SRV}/kozos -U 'nordtech.felh%${SMB_JELSZO}' -c 'put /tmp/t105.txt t105.txt; ls t105.txt'\""
ell "rossz jelszó elutasítva" "! ${CL} \"smbclient //${SRV}/kozos -U 'nordtech.felh%rosszjelszo' -c ls\""

fejlec "T106 Nyomtatás (CUPS-PDF) – LNXCL01-ről; a PDF a beküldő felhasználó ~/PDF mappájába kerül (cups-pdf.conf: Out \${HOME}/PDF)"
ell "PDF nyomtató elérhető" "${CL} 'lpstat -h ${SRV}:631 -p PDF' | tee /dev/stderr | grep -q PDF"
ell "nyomtatás -> PDF fájl készül" \
    "jel=\$(date +%s); ${CL} \"printf 'NordTech T106 %s\n' \$jel > /tmp/t106.txt; lp -h ${SRV}:631 -d PDF -t T106_\$jel /tmp/t106.txt\" && for i in \$(seq 1 20); do sudo_ find /home /var/spool/cups-pdf -path '*PDF*' -type f -name '*T106_'\$jel'*.pdf' | tee /dev/stderr | grep -q . && exit 0; sleep 2; done; exit 1"

fejlec "T107 Automatikus mentés (cron + tar.gz + LDAP-export)"
ell "cron-bejegyzés megvan" "grep -E '^[0-9*]' /etc/cron.d/nordtech-backup"
ell "mentő job RC 0" "sudo_ /usr/local/sbin/nordtech_backup.sh"
ell "a mai archívumban benne van az LDIF" "sudo_ tar -tzf /backup/lnx01_\$(date +%F).tar.gz | tee /dev/stderr | grep -c 'backup/ldap_.*\.ldif' >/dev/null"

fejlec "T108 Automatikus szoftvertelepítés (Ansible) – LNXCL01"
ell "a csomagok fent vannak (htop curl ldap-utils smbclient cups-client)" \
    "${CL} 'for c in htop curl ldap-utils smbclient cups-client; do dpkg -s \$c 2>/dev/null | grep -q \"^Status: install ok installed\" && echo \"\$c: telepítve\" || { echo \"\$c: HIÁNYZIK\"; exit 1; }; done'"

fejlec "T109 Frissítési szabályzat – automatikus frissítés tiltva (LNX01, LNXCL01)"
ell "LNX01: apt-daily / apt-daily-upgrade időzítő maszkolva és áll" \
    "for t in apt-daily.timer apt-daily-upgrade.timer; do e=\$(systemctl is-enabled \$t 2>&1); a=\$(systemctl is-active \$t 2>&1); echo \"\$t: \$e / \$a\"; [[ \$e == masked && \$a != active ]] || exit 1; done"
ell "LNX01: 20auto-upgrades = 0 (csomaglista és frissítés)" \
    "cat /etc/apt/apt.conf.d/20auto-upgrades; grep -q 'Update-Package-Lists \"0\"' /etc/apt/apt.conf.d/20auto-upgrades && grep -q 'Unattended-Upgrade \"0\"' /etc/apt/apt.conf.d/20auto-upgrades"
ell "LNXCL01: időzítők maszkolva, 20auto-upgrades = 0" \
    "ki=\$(${CL} 'systemctl is-enabled apt-daily.timer apt-daily-upgrade.timer; cat /etc/apt/apt.conf.d/20auto-upgrades'); echo \"\$ki\"; [[ \$(grep -cE '^masked\$|\"0\";' <<< \"\$ki\") -eq 4 ]]"

fejlec "Szolgáltatások (LNX01)"
ell "slapd kea named apache2 smbd cups ssh aktív" "systemctl is-active slapd kea-dhcp4-server named apache2 smbd cups ssh"

echo
ATH_SZOV=""; [[ ${ATH} -gt 0 ]] && ATH_SZOV=" (ATHELYEZVE a kereszt-fázisba: ${ATH})"
if [[ ${HIBAK} -eq 0 ]]; then echo "OSSZESITES: minden teszt PASS${ATH_SZOV}"; exit 0; fi
echo "OSSZESITES: ${HIBAK} FAIL${ATH_SZOV}"; exit 1
