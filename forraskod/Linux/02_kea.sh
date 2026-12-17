#!/usr/bin/env bash
# =============================================================================
# 02_kea.sh – DHCP szolgáltatás: ISC Kea DHCPv4
# Szerver : LNX01 (10.1.100.20)
# Split-scope: a Windows DHCP (DC01) a .100–.179, a Kea a .180–.199 tartományt
# osztja ugyanabban a 10.1.100.0/24 alhálózatban, így a két szerver nem ad ki
# ütköző címet, és ha az egyik leáll, a másik tovább szolgálja ki a klienseket.
# Futtatás: sudo bash 02_kea.sh
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a                # a needrestart ne kérdezzen a szolgáltatások újraindításáról

SERVER_IP="10.1.100.20"
CONF=/etc/kea/kea-dhcp4.conf

# --- 1. Telepítés -------------------------------------------------------------
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 install -y kea-dhcp4-server

# --- 2. Melyik hálózati kártyán van a 10.1.100.20? Azon fog figyelni a Kea ----
IFACE=$(ip -o -4 addr show | awk -v ip="${SERVER_IP}/" 'index($4, ip)==1 {print $2; exit}')
[[ -n "${IFACE}" ]] || { echo "Nincs ${SERVER_IP} cím egyik kártyán sem (netplan, lásd README)"; exit 1; }
echo "Kea interfész: ${IFACE}"

# --- 3. Konfiguráció (JSON) ----------------------------------------------------
[[ -f ${CONF}.orig ]] || cp "${CONF}" "${CONF}.orig"   # gyári fájl mentése egyszer
cat > "${CONF}" <<EOF
{
  "Dhcp4": {
    "interfaces-config": { "interfaces": [ "${IFACE}" ] },
    "lease-database": { "type": "memfile", "persist": true,
                        "name": "/var/lib/kea/kea-leases4.csv" },
    "valid-lifetime": 86400,
    "authoritative": false,
    "subnet4": [
      {
        "id": 1,
        "subnet": "10.1.100.0/24",
        "pools": [ { "pool": "10.1.100.180 - 10.1.100.199" } ],
        "option-data": [
          { "name": "routers",             "data": "10.1.100.1" },
          { "name": "domain-name-servers", "data": "10.1.100.10, 10.1.100.20" },
          { "name": "domain-name",         "data": "nordtech.hu"    }
        ]
      }
    ],
    "loggers": [ { "name": "kea-dhcp4", "severity": "INFO",
                   "output_options": [ { "output": "/var/log/kea/kea-dhcp4.log" } ] } ]
  }
}
EOF
# authoritative=false: idegen (a Windows által kiadott) bérletet nem utasít el,
# ez kell ahhoz, hogy a két DHCP szerver békében megférjen egymás mellett.

# --- 4. Szintaxis-ellenőrzés, majd indítás ------------------------------------
mkdir -p /var/log/kea
chown _kea:_kea /var/log/kea
kea-dhcp4 -t "${CONF}"
systemctl enable kea-dhcp4-server
systemctl restart kea-dhcp4-server
sleep 2
systemctl is-active --quiet kea-dhcp4-server || { echo "HIBA: a kea-dhcp4-server nem indult el" >&2; journalctl -u kea-dhcp4-server -n 20 --no-pager >&2; exit 1; }
systemctl --no-pager status kea-dhcp4-server | head -n 5
echo "Kész: Kea DHCP osztja a 10.1.100.180–199 címeket (${IFACE})."
