#!/usr/bin/env bash
# =============================================================================
# 01_ldap.sh – Címtárszolgáltatás: OpenLDAP (slapd) telepítése
# Szerver : LNX01 (Ubuntu Server, 10.1.100.20)
# Bázis DN: dc=nordtech,dc=hu
# Felhaszn.: ../../adatbazis/users.csv (közös a Windows AD-vel)
# Futtatás: sudo bash 01_ldap.sh [users.csv]
# =============================================================================
set -euo pipefail                      # hiba esetén azonnal álljon le

[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }

# --- Változók (vizsga-demó jelszavak, a dokumentációban rögzítve) -----------
DOMAIN="nordtech.hu"
BASE_DN="dc=nordtech,dc=hu"
ADMIN_DN="cn=admin,${BASE_DN}"
ADMIN_PW="Admin123!"                   # LDAP adminisztrátor jelszava
export DEBIAN_FRONTEND=noninteractive  # az apt ne kérdezzen semmit
export NEEDRESTART_MODE=a                # a needrestart ne kérdezzen a szolgáltatások újraindításáról

# --- 1. A telepítő kérdéseinek előre megválaszolása (debconf) ----------------
debconf-set-selections <<EOF
slapd slapd/internal/adminpw password ${ADMIN_PW}
slapd slapd/internal/generated_adminpw password ${ADMIN_PW}
slapd slapd/password1 password ${ADMIN_PW}
slapd slapd/password2 password ${ADMIN_PW}
slapd slapd/domain string ${DOMAIN}
slapd shared/organization string NordTech Kft.
slapd slapd/no_configuration boolean false
slapd slapd/move_old_database boolean true
slapd slapd/purge_database boolean false
EOF

# --- 2. Csomagok: slapd = LDAP szerver, ldap-utils = parancssori eszközök ----
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 install -y slapd ldap-utils

# Ha a slapd már más domainnel volt telepítve, újrakonfiguráljuk a fenti válaszokkal
systemctl start slapd 2>/dev/null || true   # leállt szolgáltatás miatt ne konfiguráljuk újra feleslegesen
if ! ldapsearch -x -H ldap://localhost -b "${BASE_DN}" -s base >/dev/null 2>&1; then
    dpkg-reconfigure -f noninteractive slapd
fi
systemctl enable --now slapd

# --- 3. Felhasználók és csoportok az adatbazis/users.csv-ből (LDIF) ------------
# CSV fejléc: felhasznalo,vezeteknev,keresztnev,osztaly,csoport,jelszo
# Ugyanebből a fájlból dolgozik a Windows AD szkript is (01_ad.ps1).
CSV="${1:-$(dirname "$0")/../../adatbazis/users.csv}"
[[ -f "${CSV}" ]] || { echo "Nem találom: ${CSV}  (használat: sudo bash $0 [users.csv])"; exit 1; }
LDIF=/tmp/nordtech_users.ldif

# Ékezetes érték LDIF-ben csak base64-gyel adható meg ("attr:: base64")
attr() {
    if LC_ALL=C grep -q '[^ -~]' <<<"$2"; then
        printf '%s:: %s\n' "$1" "$(printf '%s' "$2" | base64 -w0)"
    else
        printf '%s: %s\n' "$1" "$2"
    fi
}

# Szervezeti egységek
cat > "${LDIF}" <<EOF
dn: ou=People,${BASE_DN}
objectClass: organizationalUnit
ou: People

dn: ou=Groups,${BASE_DN}
objectClass: organizationalUnit
ou: Groups

EOF

# Csoportok (posixGroup): a CSV "csoport" oszlopának egyedi értékei, GID 6001-től
declare -A GID
NEXT_GID=6001
while IFS=, read -r _ _ _ _ CSOPORT _; do
    [[ -n "${GID[$CSOPORT]:-}" ]] && continue
    GID[$CSOPORT]=${NEXT_GID}; NEXT_GID=$((NEXT_GID + 1))
done < <(tail -n +2 "${CSV}" | tr -d '\r')

for CSOPORT in "${!GID[@]}"; do
    {
        echo "dn: cn=${CSOPORT},ou=Groups,${BASE_DN}"
        echo "objectClass: posixGroup"
        echo "cn: ${CSOPORT}"
        echo "gidNumber: ${GID[$CSOPORT]}"
        # a csoport tagjai
        tr -d '\r' < "${CSV}" | awk -F, -v g="${CSOPORT}" 'NR>1 && $5==g {print "memberUid: " $1}'
        echo
    } >> "${LDIF}"
done

# Felhasználók (inetOrgPerson + posixAccount), UID 5001-től.
# A jelszót SSHA hash-ként tároljuk, nem nyílt szövegként.
UIDN=5001
while IFS=, read -r LOGIN SN GN OSZTALY CSOPORT JELSZO; do
    {
        echo "dn: uid=${LOGIN},ou=People,${BASE_DN}"
        echo "objectClass: inetOrgPerson"
        echo "objectClass: posixAccount"
        echo "objectClass: shadowAccount"
        echo "uid: ${LOGIN}"
        attr cn "${GN} ${SN}"
        attr sn "${SN}"
        attr givenName "${GN}"
        attr ou "${OSZTALY}"
        echo "mail: ${LOGIN}@${DOMAIN}"
        echo "uidNumber: ${UIDN}"
        echo "gidNumber: ${GID[$CSOPORT]}"
        echo "homeDirectory: /home/${LOGIN}"
        echo "loginShell: /bin/bash"
        echo "userPassword: $(slappasswd -s "${JELSZO}")"
        echo
    } >> "${LDIF}"
    UIDN=$((UIDN + 1))
done < <(tail -n +2 "${CSV}" | tr -d '\r')

# -c: a már létező bejegyzéseken nem áll meg (többször is futtatható).
# Csak az "Already exists (68)" hibát engedjük el; minden más hiba (rossz jelszó, leállt slapd,
# sémahiba) megállítja a szkriptet.
KOD=0
KIMENET=$(ldapadd -c -x -D "${ADMIN_DN}" -w "${ADMIN_PW}" -f "${LDIF}" 2>&1) || KOD=$?
rm -f "${LDIF}"
if [[ ${KOD} -ne 0 && ${KOD} -ne 68 ]] || grep -E '^ldap_add: ' <<<"${KIMENET}" | grep -vq 'Already exists (68)'; then
    echo "${KIMENET}"
    echo "HIBA: ldapadd (kód: ${KOD})" >&2
    exit 1
fi

# --- 4. Ellenőrzés ----------------------------------------------------------
echo "=== LDAP felhasználók ==="
ldapsearch -x -LLL -b "ou=People,${BASE_DN}" "(objectClass=posixAccount)" uid cn
VART=$(tail -n +2 "${CSV}" | tr -d '\r' | grep -c .)
VAN=$(ldapsearch -x -LLL -b "ou=People,${BASE_DN}" "(objectClass=posixAccount)" uid | grep -c '^uid:')
[[ ${VAN} -ge ${VART} ]] || { echo "HIBA: az LDAP-ban ${VAN} felhasználó van, a CSV-ben ${VART}" >&2; exit 1; }
echo "Kész: OpenLDAP fut, bázis: ${BASE_DN}"
