#!/usr/bin/env bash
# =============================================================================
# 04_apache.sh – Webszolgáltatás: Apache2, HTTP → HTTPS (self-signed tanúsítvány)
# Szerver : LNX01 (10.1.100.20), név: www.nordtech.hu
# Futtatás: sudo bash 04_apache.sh
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a                # a needrestart ne kérdezzen a szolgáltatások újraindításáról

FQDN="www.nordtech.hu"
CRT=/etc/ssl/certs/nordtech.crt
KEY=/etc/ssl/private/nordtech.key
WEBROOT=/var/www/nordtech

# --- 1. Telepítés -------------------------------------------------------------
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 install -y apache2 openssl curl

# --- 2. Önaláírt tanúsítvány (365 nap, RSA 2048) --------------------------------
# SAN: a böngésző a subjectAltName-et ellenőrzi, ezért a név és az IP is benne van.
if [[ ! -f ${CRT} ]]; then
    openssl req -x509 -nodes -newkey rsa:2048 -days 365 \
        -keyout "${KEY}" -out "${CRT}" \
        -subj "/C=HU/L=Budapest/O=NordTech Kft./CN=${FQDN}" \
        -addext "subjectAltName=DNS:${FQDN},DNS:lnx01.nordtech.hu,IP:10.1.100.20"
    chmod 600 "${KEY}"
fi

# --- 3. Intranet kezdőlap ---------------------------------------------------------
mkdir -p "${WEBROOT}"
cat > "${WEBROOT}/index.html" <<'EOF'
<!DOCTYPE html>
<html lang="hu"><head><meta charset="utf-8"><title>NordTech intranet</title></head>
<body><h1>NordTech Kft. – Linux intranet (LNX01)</h1>
<p>Apache2 HTTPS kapcsolaton keresztül.</p></body></html>
EOF

# --- 4. Virtuális hosztok: a 80-as port átirányít a 443-ra --------------------------
cat > /etc/apache2/sites-available/nordtech.conf <<EOF
<VirtualHost *:80>
    ServerName ${FQDN}
    Redirect permanent / https://${FQDN}/
</VirtualHost>

<VirtualHost *:443>
    ServerName ${FQDN}
    DocumentRoot ${WEBROOT}
    SSLEngine on
    SSLCertificateFile    ${CRT}
    SSLCertificateKeyFile ${KEY}
    ErrorLog  \${APACHE_LOG_DIR}/nordtech_error.log
    CustomLog \${APACHE_LOG_DIR}/nordtech_access.log combined
</VirtualHost>
EOF

a2enmod ssl                      # SSL modul bekapcsolása
a2dissite 000-default            # gyári oldal kikapcsolása
a2ensite nordtech                # saját oldal bekapcsolása

# --- 5. Ellenőrzés, újraindítás, teszt ---------------------------------------------
apache2ctl configtest
systemctl enable apache2
systemctl restart apache2
systemctl is-active --quiet apache2 || { echo "HIBA: az apache2 nem indult el" >&2; journalctl -u apache2 -n 20 --no-pager >&2; exit 1; }
echo "=== Teszt ==="
curl -sI  http://127.0.0.1/  | head -n 1                         # 301 átirányítás
curl -sk  https://127.0.0.1/ | grep -o '<h1>.*</h1>'              # -k: self-signed
echo "Kész: https://${FQDN} (https://10.1.100.20)"
