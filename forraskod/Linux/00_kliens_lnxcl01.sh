#!/usr/bin/env bash
# =============================================================================
# 00_kliens_lnxcl01.sh – Az LNXCL01 Linux kliens előkészítése (egy parancs, kézi lépés nélkül)
# Gép     : LNXCL01 (az LNX01 alap pillanatképéről készült klón, Ubuntu)
# Futtatás: sudo bash 00_kliens_lnxcl01.sh        (vagy: sudo IFACE=enp0s3 bash ...)
#  1. gépnév: lnxcl01
#  2. statikus IP a belső NT-LAN kártyán: 10.1.100.30/24, DNS: 10.1.100.20, 10.1.100.10
#  3. a NAT (internet) kártya DHCP-s DNS-e kikapcsolva (a belső DNS az elsődleges), DHCP-azonosító: MAC;
#     saját machine-id (a klón az LNX01-étől örökölte)
#  4. openssh-server (az LNX01 Ansible-je ezen keresztül telepít) és nmap (a T102 teszthez)
# Többször is futtatható; hiba esetén nem nulla kilépési kóddal áll meg.
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=a
GEPNEV=lnxcl01
IP=10.1.100.30
naplo() { echo "$(date '+%F %T')  $*"; }

# --- Elakadás elleni háló: ha a kernel soft lockupot (CPU-elakadást) észlel, 10 s múlva újraindul
# (Hyper-V NEM módban a 2 vCPU-s vendégnél TSC-eltérést mértünk; egy elakadt vendég így nem marad csendben állva,
# és a napló megmarad). Visszaállítás: rm /etc/sysctl.d/90-nordtech-elakadas.conf && sysctl --system
cat > /etc/sysctl.d/90-nordtech-elakadas.conf <<'SYSCTL'
kernel.softlockup_panic = 1
kernel.panic = 10
SYSCTL
sysctl -q -p /etc/sysctl.d/90-nordtech-elakadas.conf
naplo "elakadás elleni háló beállítva (softlockup -> újraindulás)"

# 1. Gépnév
[[ "$(hostname)" == "${GEPNEV}" ]] || hostnamectl set-hostname "${GEPNEV}"
if grep -q '^127\.0\.1\.1' /etc/hosts; then
    sed -i "s/^127\.0\.1\.1.*/127.0.1.1 ${GEPNEV}.nordtech.hu ${GEPNEV}/" /etc/hosts
else
    echo "127.0.1.1 ${GEPNEV}.nordtech.hu ${GEPNEV}" >> /etc/hosts
fi
naplo "gépnév: ${GEPNEV}"

# 2. Statikus IP + DNS a belső kártyán (a NAT-kártya az, amelyiken az alapértelmezett útvonal van).
#    A "~." keresési tartomány: minden névfeloldás a belső DNS-en megy (a NAT-kártyán nincs DNS).
NAT=$(ip -o route show default | awk '{print $5; exit}')
if [[ -z "${IFACE:-}" ]]; then
    IFACE=$(ip -o -4 addr show | awk -v ip=" ${IP}/" 'index($0, ip) {print $2; exit}')
    [[ -n "${IFACE}" ]] || IFACE=$(ip -o link show | awk -F': ' '{print $2}' | sed 's/@.*//' \
                | grep -v -x -e lo -e "${NAT:-nincs}" | head -n 1)
fi
[[ -n "${IFACE:-}" ]] || { naplo "HIBA: nem találom a belső kártyát (add meg: IFACE=...)"; exit 1; }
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
if ! cmp -s "${UJ}" /etc/netplan/60-nordtech.yaml; then
    install -m 600 "${UJ}" /etc/netplan/60-nordtech.yaml
    netplan apply
    sleep 3
fi
unlink "${UJ}"
# Indulás után a NetworkManager kb. egy percig még nem aktiválja a netplan-kapcsolatot (mért: éles LNXCL01, a gép
# 61 s-mal az indulás után: a cím 1 s múlva még nem volt fent): legfeljebb 60 s várakozás, félúton egy netplan apply
for i in $(seq 1 30); do
    ip -o -4 addr show | grep -c " ${IP}/" >/dev/null && break
    [[ ${i} -eq 15 ]] && netplan apply
    sleep 2
done
ip -o -4 addr show | grep -c " ${IP}/" >/dev/null || { naplo "HIBA: a ${IP} cím nem állt be (${IFACE})"; exit 1; }
resolvectl domain "${IFACE}" nordtech.local '~.'
naplo "IP: ${IP}/24 (${IFACE}), DNS: 10.1.100.20, 10.1.100.10"

# 3. NAT-kártya DNS-e ki (tartósan NetworkManagerben, azonnal a resolvectl-lel)
if [[ -n "${NAT}" ]] && command -v nmcli >/dev/null && nmcli -t -f DEVICE,STATE dev | grep -c "^${NAT}:connected" >/dev/null; then
    KAPCS=$(nmcli -g GENERAL.CONNECTION dev show "${NAT}")
    # a NAT-DHCP a MAC alapján azonosítsa a klienst: a klón machine-id-alapú azonosítója az LNX01-ével egyezne,
    # és a VirtualBox DHCP-je ugyanazt a bérletet adná (a porttovábbítás rossz címre menne) – a következő csatlakozástól hat
    nmcli con modify "${KAPCS}" ipv4.ignore-auto-dns yes ipv6.ignore-auto-dns yes ipv4.dhcp-client-id mac
    resolvectl dns "${NAT}" ""
    naplo "NAT-kártya (${NAT}) DHCP-s DNS-e kikapcsolva"
fi

# 3/b. Saját machine-id: a klón az LNX01 pillanatképéből örökölte (egyezne az LNX01-ével) – egyszer újragenerálja
if [[ ! -f /etc/nordtech_machine_id_uj ]]; then
    rm -f /etc/machine-id /var/lib/dbus/machine-id
    systemd-machine-id-setup >/dev/null
    ln -sf /etc/machine-id /var/lib/dbus/machine-id
    date '+%F %T' > /etc/nordtech_machine_id_uj
    naplo "új machine-id: $(cat /etc/machine-id)"
fi

# 4. SSH-kiszolgáló (előtte: működik-e a névfeloldás a belső DNS-en át)
getent hosts archive.ubuntu.com >/dev/null || { naplo "HIBA: nincs névfeloldás (10.1.100.20 elérhető?)"; exit 1; }
# ha már telepítve van, nem kell apt (friss gépen az unattended-upgrades sokáig fogja a dpkg-zárat)
# friss klónon a rendszerindításkori automatikus frissítés (kb. 300 csomag) óráig fogja a dpkg-zárat: szabályos leállítás
# (SIGTERM: a folyamatban lévő csomagot befejezi, utána kilép), mint a 00_mind.sh-ban; a napi időzítő marad
pkill -f 'unattended-upgrade --download-only' 2>/dev/null || true     # szándékos || true: ha nem fut, nincs teendő
if pgrep -f '/usr/bin/unattended-upgrade' >/dev/null; then
    k=$(date +%s)
    timeout 900 systemctl stop apt-daily-upgrade.service || true     # szándékos || true: alább a folyamatot is megvárjuk
    pkill -TERM -f '/usr/bin/unattended-upgrade' 2>/dev/null || true
    for i in $(seq 1 180); do pgrep -f '/usr/bin/unattended-upgrade' >/dev/null || break; sleep 5; done
    naplo "futó automatikus frissítés szabályosan leállítva ($(( $(date +%s) - k )) s)"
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
naplo "automatikus frissítés tiltva (apt-daily/-upgrade időzítő maszkolva, 20auto-upgrades = 0)"
for c in openssh-server nmap; do    # nmap: a T102 teszt DHCPDISCOVER-éhez
    dpkg -s "$c" 2>/dev/null | grep -c '^Status: install ok installed' >/dev/null || apt-get -o DPkg::Lock::Timeout=600 install -y "$c"
done
systemctl enable --now ssh
systemctl is-active --quiet ssh || { naplo "HIBA: az ssh szolgáltatás nem fut"; exit 1; }
naplo "KÉSZ: ${GEPNEV} (${IP}), SSH fut. Következő: az LNX01-en  bash ansible/futtatas.sh"
