#!/usr/bin/env bash
# =============================================================================
# 00_mind.sh – Az LNX01 teljes, automatikus telepítése egy paranccsal
# Szerver : LNX01 (Ubuntu Server 22.04, 10.1.100.20)
# Futtatás: sudo bash 00_mind.sh            (vagy: sudo IFACE=enp0s3 bash 00_mind.sh)
#  1. statikus IP (netplan) a belső NT-LAN kártyára – kimarad, ha a cím már megvan
#  2. 01_ldap.sh … 06_backup.sh sorban, egyenként időkorláttal (timeout)
# Napló   : /var/log/nordtech/<szkript>.log, állapot: /var/log/nordtech/allapot.txt
# Utána (NEM sudo-val, a saját felhasználóddal): bash ansible/futtatas.sh
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a

cd "$(dirname "$(readlink -f "$0")")"  # a szkriptek mappája
IP="10.1.100.20"
NAPLO=/var/log/nordtech
ALLAPOT="${NAPLO}/allapot.txt"
IDOKORLAT=1200                         # 20 perc / szkript (kb. a várható idő kétszerese)
mkdir -p "${NAPLO}"

allapot() { echo "$(date '+%F %T')  $1  $2" | tee -a "${ALLAPOT}"; }

# --- Elakadás elleni háló: ha a kernel soft lockupot (CPU-elakadást) észlel, 10 s múlva újraindul
# (Hyper-V NEM módban a 2 vCPU-s vendégnél TSC-eltérést mértünk; egy elakadt vendég így nem marad csendben állva,
# és a napló megmarad). Visszaállítás: rm /etc/sysctl.d/90-nordtech-elakadas.conf && sysctl --system
cat > /etc/sysctl.d/90-nordtech-elakadas.conf <<'SYSCTL'
kernel.softlockup_panic = 1
kernel.panic = 10
SYSCTL
sysctl -q -p /etc/sysctl.d/90-nordtech-elakadas.conf
allapot sysctl "elakadás elleni háló: softlockup -> újraindulás 10 s múlva"

# --- 0. Az automatikus frissítés ne fogja a csomagkezelőt telepítés közben ---------------
# Rendszerindítás után az unattended-upgrade (apt-daily) percekig zárolja a dpkg-t, ezért
# a 01_ldap.sh több mint 10 percig csak várakozott ("Waiting for cache lock"). A háttérfrissítést
# a telepítés idejére szüneteltetjük; a sikeres tesztek után az indító 16. lépése engedi vissza. A csak letöltő (download-only)
# futást biztonságos leállítani. A valódi frissítést (apt-daily-upgrade) is szabályosan leállítjuk: az
# unattended-upgrade a SIGTERM-re a folyamatban lévő csomagot még befejezi, utána kilép (mint gépleállításkor);
# friss gépen ez a frissítés egy óránál tovább is futhat, és addig fogja a dpkg-zárat (mért: 54 perc).
# szándékos || true: ha a timer/folyamat nem létezik vagy már áll, az nem hiba
systemctl stop apt-daily.timer apt-daily-upgrade.timer 2>/dev/null || true
pkill -f 'unattended-upgrade --download-only' 2>/dev/null || true
systemctl stop apt-daily.service 2>/dev/null || true
# a oneshot szolgáltatás futás közben "activating" állapotú (az is-active --quiet ezt nem jelzi), ezért a folyamatot is nézzük
if pgrep -f '/usr/bin/unattended-upgrade' >/dev/null || systemctl is-active apt-daily-upgrade.service | grep -cE '^(active|activating)$' >/dev/null; then
    k=$(date +%s)
    timeout 900 systemctl stop apt-daily-upgrade.service || allapot apt "FIGYELMEZTETES: az apt-daily-upgrade 15 perc alatt sem allt le"
    # ha nem a szolgáltatásból indult (kézi / rendszerindításkori futás): SIGTERM, ugyanaz a szabályos leállás
    pkill -TERM -f '/usr/bin/unattended-upgrade' 2>/dev/null || true
    for i in $(seq 1 180); do pgrep -f '/usr/bin/unattended-upgrade' >/dev/null || break; sleep 5; done
    allapot apt "futo automatikus frissites szabalyosan leallitva ($(( $(date +%s) - k )) s)"
fi
# félbeszakadt dpkg-állapot rendezése MINDIG (pl. ha az indító a leállításkor kényszerítve állította le a frissítést,
# ez a klónba is átkerül); szándékos || true: ha nincs félbehagyott csomag, nincs teendő
dpkg --configure -a || true
# Frissítési szabályzat (jóváhagyott döntés): a telepítés és a tesztek IDEJÉRE nincs automatikus frissítés
# (ne induljon frissítés, ami a telepítést / a teszteket megakasztja): az időzítők leállítva + letiltva + maszkolva,
# a 20auto-upgrades kikapcsolva. A sikeres tesztek után az indító (16. lépés) visszaengedi; mi nem indítunk frissítést.
# Hibával megszakadt telepítésnél a tiltás marad (ne frissüljön a félkész rendszer).
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer unattended-upgrades.service 2>/dev/null || true   # szándékos: régebbi rendszeren hiányozhat egy unit
systemctl mask apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1 || true
printf 'APT::Periodic::Update-Package-Lists "0";\nAPT::Periodic::Unattended-Upgrade "0";\n' > /etc/apt/apt.conf.d/20auto-upgrades
allapot apt "automatikus frissítés tiltva (apt-daily/-upgrade időzítő maszkolva, 20auto-upgrades = 0)"

# --- 1. Statikus IP + DNS a belső kártyán (netplan) ------------------------------
# A belső kártya: amelyiken a cím már megvan, különben amelyiken NEM az alapértelmezett (NAT)
# útvonal van; vagy IFACE=... adja meg. A "~." keresési tartomány miatt a systemd-resolved
# MINDEN névfeloldást a belső DNS-re küld (a NAT-kártyán nincs DNS, lásd 1/b).
NAT=$(ip -o route show default | awk '{print $5; exit}')
if [[ -z "${IFACE:-}" ]]; then
    IFACE=$(ip -o -4 addr show | awk -v ip=" ${IP}/" 'index($0, ip) {print $2; exit}')
    [[ -n "${IFACE}" ]] || IFACE=$(ip -o link show | awk -F': ' '{print $2}' | sed 's/@.*//' \
                | grep -v -x -e lo -e "${NAT:-nincs}" | head -n 1)
fi
[[ -n "${IFACE:-}" ]] || { allapot netplan "HIBA (nem találom a belső kártyát, add meg: IFACE=...)"; exit 1; }
UJ=$(mktemp)
cat > "${UJ}" <<EOF
network:
  version: 2
  ethernets:
    ${IFACE}:
      dhcp4: false
      addresses: [${IP}/24]
      nameservers: {addresses: [10.1.100.20, 10.1.100.10], search: [nordtech.local, "~."]}
EOF
if cmp -s "${UJ}" /etc/netplan/60-nordtech.yaml; then
    allapot netplan "KIHAGYVA (${IFACE} = ${IP}/24 már beállítva)"
else
    install -m 600 "${UJ}" /etc/netplan/60-nordtech.yaml
    netplan apply
    sleep 3
    ip -o -4 addr show | grep -c " ${IP}/" >/dev/null || { allapot netplan "HIBA (${IFACE})"; exit 1; }
    allapot netplan "OK (${IFACE} = ${IP}/24)"
fi
unlink "${UJ}"
# Amíg a saját BIND nem fut, a belső DNS-t a futó rendszerben (nem tartósan) kivesszük: a DC01 a telepítése alatt
# él, de még nincs DNS-e, és a systemd-resolved a "Connection refused" választ az egész lekérdezés hibájának veszi
# (a NAT DNS-t sem próbálja tovább; mért: Kicsi profil, 01_ldap.sh). A nat_dns_ki teszi vissza a 03_bind9.sh után.
if systemctl is-active --quiet named; then
    resolvectl domain "${IFACE}" nordtech.local '~.'     # ismételt futás: a BIND már fut, a belső DNS használható
else
    resolvectl dns "${IFACE}" ""; resolvectl domain "${IFACE}" ""
fi

# --- 1/b. Gépnév (a NAT-kártya DNS-e a 03_bind9.sh után kapcsol ki, lásd nat_dns_ki) -----
GEPNEV=lnx01
if [[ "$(hostname)" != "${GEPNEV}" ]]; then
    hostnamectl set-hostname "${GEPNEV}"
fi
if grep -q '^127\.0\.1\.1' /etc/hosts; then
    sed -i "s/^127\.0\.1\.1.*/127.0.1.1 ${GEPNEV}.nordtech.hu ${GEPNEV}/" /etc/hosts
else
    echo "127.0.1.1 ${GEPNEV}.nordtech.hu ${GEPNEV}" >> /etc/hosts
fi
allapot gepnev "OK (${GEPNEV})"
# A NAT (internet) kártya DHCP-ből kapott DNS-ét a végleges állapotban nem használjuk: minden névfeloldás a belső
# BIND9-en (10.1.100.20) és a DC01-en megy át, a külső neveket a BIND továbbítja. A kikapcsolás CSAK a 03_bind9.sh
# sikere után jön: addig a DC01 DNS-e (AD-telepítés, újraindítás) még nem él, és a belső DNS-sel az apt nem érné el a
# tükröt (mért: Kicsi profil, 01_ldap.sh 11 perc „Átmeneti hiba ... feloldása közben”, majd HIBA). Addig a belső
# kártyán nincs futásidejű DNS (lásd fent), így minden lekérdezés a NAT DNS-ére megy.
nat_dns_ki() {
    resolvectl dns "${IFACE}" 10.1.100.20 10.1.100.10     # a belső DNS vissza (a netplan-fájlban tartósan is így van)
    resolvectl domain "${IFACE}" nordtech.local '~.'
    if [[ -n "${NAT}" ]] && command -v nmcli >/dev/null && nmcli -t -f DEVICE,STATE dev | grep -c "^${NAT}:connected" >/dev/null; then
        KAPCS=$(nmcli -g GENERAL.CONNECTION dev show "${NAT}")
        if [[ "$(nmcli -g ipv4.ignore-auto-dns con show "${KAPCS}")" != "yes" ]]; then
            # tartós beállítás (újraindítás után); a kapcsolatot NEM bontjuk (azon fut az SSH)
            nmcli con modify "${KAPCS}" ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes
        fi
        resolvectl dns "${NAT}" ""          # azonnali hatás a futó rendszerben is
        resolvectl domain "${NAT}" ""
        allapot nat-dns "OK (${NAT}: DHCP-s DNS kikapcsolva)"
    fi
}

# --- 2. Szolgáltatás-szkriptek sorban; az első hibánál megáll ------------------------
for SZKRIPT in 01_ldap.sh 02_kea.sh 03_bind9.sh 04_apache.sh 05_samba_cups.sh 06_backup.sh; do
    LOG="${NAPLO}/${SZKRIPT%.sh}.log"
    allapot "${SZKRIPT}" INDUL
    KOD=0
    timeout "${IDOKORLAT}" bash "./${SZKRIPT}" > "${LOG}" 2>&1 || KOD=$?
    if [[ ${KOD} -eq 0 ]]; then
        allapot "${SZKRIPT}" OK
        [[ "${SZKRIPT}" == 03_bind9.sh ]] && nat_dns_ki     # a BIND már továbbít: innen csak a belső DNS
    else
        [[ ${KOD} -eq 124 ]] && EREDMENY=IDOTULLEPES || EREDMENY="HIBA (kód: ${KOD})"
        allapot "${SZKRIPT}" "${EREDMENY}"
        echo "--- ${LOG} vége ---"; tail -n 20 "${LOG}"
        exit 1
    fi
done

allapot mind KESZ
echo "Következő lépés (NEM sudo-val): bash ansible/futtatas.sh"
echo "  jelszókérés nélkül: CEL_JELSZO='<LNXCL01 jelszó>' bash ansible/futtatas.sh"
