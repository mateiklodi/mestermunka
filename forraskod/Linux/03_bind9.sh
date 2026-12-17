#!/usr/bin/env bash
# =============================================================================
# 03_bind9.sh – DNS szolgáltatás: BIND9
# Szerver : LNX01 (10.1.100.20)
# Elsődleges (master) zóna: nordtech.hu + fordított zóna 100.1.10.in-addr.arpa
# Továbbító (forwarder): ami nem a mi zónánk, azt külső DNS-nek továbbítja.
# Futtatás: sudo bash 03_bind9.sh
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a                # a needrestart ne kérdezzen a szolgáltatások újraindításáról

ZONE="nordtech.hu"
REVZONE="100.1.10.in-addr.arpa"
SERIAL=$(date +%Y%m%d01)               # sorozatszám: ÉÉÉÉHHNN01

# --- 1. Telepítés -------------------------------------------------------------
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 install -y bind9 bind9-utils dnsutils

# --- 2. Általános beállítások: kitől fogad kérést, hova továbbít ---------------
cat > /etc/bind/named.conf.options <<'EOF'
options {
    directory "/var/cache/bind";
    recursion yes;                               // rekurzív feloldás a belső kliensnek
    allow-query     { localhost; 10.0.0.0/8; };  // csak a NordTech belső hálózata
    allow-recursion { localhost; 10.0.0.0/8; };
    forwarders { 8.8.8.8; 1.1.1.1; };            // továbbító DNS szerverek
    forward only;
    dnssec-validation auto;
    validate-except { "nordtech.local"; };       // az AD-zóna nincs aláírva
    listen-on { any; };
    listen-on-v6 { any; };
};
EOF

# --- 3. Zónák deklarálása -------------------------------------------------------
cat > /etc/bind/named.conf.local <<EOF
zone "${ZONE}" {
    type master;
    file "/etc/bind/db.${ZONE}";
};
zone "${REVZONE}" {
    type master;
    file "/etc/bind/db.10.1.100";
};
// Az AD (Windows) tartomány neveit a DC01 DNS-e oldja fel
zone "nordtech.local" {
    type forward;
    forward only;
    forwarders { 10.1.100.10; };
};
EOF

# --- 4. Előre (név → IP) zóna ---------------------------------------------------
cat > "/etc/bind/db.${ZONE}" <<EOF
\$TTL 86400
@       IN SOA  ns1.${ZONE}. admin.${ZONE}. (
                ${SERIAL} ; serial
                3600       ; refresh
                900        ; retry
                604800     ; expire
                86400 )    ; negatív TTL
@       IN NS   ns1.${ZONE}.
@       IN A    10.1.100.20
ns1     IN A    10.1.100.20
lnx01   IN A    10.1.100.20
dc01    IN A    10.1.100.10
lnxcl01 IN A    10.1.100.30
www     IN CNAME lnx01
ldap    IN CNAME lnx01
EOF

# --- 5. Fordított (IP → név) zóna -----------------------------------------------
cat > /etc/bind/db.10.1.100 <<EOF
\$TTL 86400
@       IN SOA  ns1.${ZONE}. admin.${ZONE}. (
                ${SERIAL} 3600 900 604800 86400 )
@       IN NS   ns1.${ZONE}.
10      IN PTR  dc01.${ZONE}.
20      IN PTR  lnx01.${ZONE}.
30      IN PTR  lnxcl01.${ZONE}.
EOF

# --- 6. Szintaxis-ellenőrzés és újraindítás ---------------------------------------
named-checkconf
named-checkzone "${ZONE}" "/etc/bind/db.${ZONE}"
named-checkzone "${REVZONE}" /etc/bind/db.10.1.100
systemctl enable named
systemctl restart named
systemctl is-active --quiet named || { echo "HIBA: a named nem indult el" >&2; journalctl -u named -n 20 --no-pager >&2; exit 1; }

# --- 7. Teszt -----------------------------------------------------------------------
echo "=== Teszt ==="
dig +short @127.0.0.1 www.${ZONE}       # saját zóna
dig +short @127.0.0.1 -x 10.1.100.10    # fordított feloldás
dig +short @127.0.0.1 intranet.nordtech.local || echo "(nordtech.local: a DC01 nem érhető el)"
dig +short @127.0.0.1 ubuntu.com || echo "(továbbító: internet nélkül nem válaszol)"
echo "Kész: BIND9 fut, zóna: ${ZONE}"
