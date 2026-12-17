#!/usr/bin/env bash
# =============================================================================
# 06_backup.sh – Automatizált mentés: cron + tar, 7 napos rotáció
# Szerver : LNX01 (10.1.100.20)
# Mit ment: szolgáltatás-konfigok (/etc), LDAP adatbázis (slapcat), weboldal,
#           Samba közös mappa.  Hova: /backup/lnx01_ÉÉÉÉ-HH-NN.tar.gz
# Mikor   : minden nap 02:00-kor (cron), a 7 napnál régebbi mentés törlődik.
# Futtatás: sudo bash 06_backup.sh   (telepíti a cron feladatot + egy próbamentés)
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }

JOB=/usr/local/sbin/nordtech_backup.sh
CRON=/etc/cron.d/nordtech-backup

# --- 1. A tényleges mentő szkript (ezt hívja a cron) ---------------------------
cat > "${JOB}" <<'EOF'
#!/usr/bin/env bash
# NordTech LNX01 napi mentés – a 06_backup.sh hozta létre
set -euo pipefail
export PATH=/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin   # cron alatt szűk a PATH (slapcat a /usr/sbin-ben van)
DEST=/backup
KEEP_DAYS=7
STAMP=$(date +%F)
mkdir -p "${DEST}"
chmod 700 "${DEST}"

hiba() { logger -p user.err -t nordtech-backup "HIBA: $1"; echo "HIBA: $1" >&2; exit 1; }

# LDAP adatbázis exportja LDIF-be (a futó adatbázist így lehet konzisztensen menteni)
LDIF="${DEST}/ldap_${STAMP}.ldif"
slapcat -n 1 > "${LDIF}" || hiba "slapcat sikertelen"
[[ -s "${LDIF}" ]] || hiba "az LDAP-export üres: ${LDIF}"

# Archívum: konfigok + LDAP export + web + közös mappa
# (tar kilépési kód: 0 = rendben, 1 = egy fájl mentés közben változott (figyelmeztetés), >1 = hiba)
ARCHIV="${DEST}/lnx01_${STAMP}.tar.gz"
KOD=0
tar -czf "${ARCHIV}" --ignore-failed-read \
    /etc/ldap /etc/kea /etc/bind /etc/apache2 /etc/samba /etc/cups \
    /var/www/nordtech /srv/samba "${LDIF}" || KOD=$?
[[ ${KOD} -le 1 ]] || hiba "tar kilépési kód: ${KOD}"
[[ -s "${ARCHIV}" ]] || hiba "az archívum üres vagy hiányzik: ${ARCHIV}"
tar -tzf "${ARCHIV}" | grep -c "ldap_${STAMP}.ldif" >/dev/null || hiba "az LDAP-export nincs az archívumban"
rm -f "${DEST}/ldap_${STAMP}.ldif"

# Rotáció: a 7 napnál régebbi archívumok törlése
find "${DEST}" -name 'lnx01_*.tar.gz' -mtime +$((KEEP_DAYS - 1)) -delete

logger -t nordtech-backup "Mentes kesz: ${DEST}/lnx01_${STAMP}.tar.gz"
EOF
chmod 750 "${JOB}"

# --- 2. Cron ütemezés: perc óra nap hónap hét_napja felhasználó parancs -----------
cat > "${CRON}" <<EOF
# NordTech LNX01 napi mentés 02:00-kor
0 2 * * * root ${JOB}
EOF
chmod 644 "${CRON}"

# --- 3. Próbamentés most, és az eredmény kiírása -----------------------------------
"${JOB}"
echo "=== Mentések ==="
ls -lh /backup/
echo "Kész: napi mentés 02:00-kor, 7 nap megőrzés (${CRON})."
