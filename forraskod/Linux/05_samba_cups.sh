#!/usr/bin/env bash
# =============================================================================
# 05_samba_cups.sh – Fájl- és nyomtatómegosztás: Samba + CUPS (PDF-nyomtató)
# Szerver : LNX01 (10.1.100.20)
#  - \\10.1.100.20\kozos  : közös mappa, csak a "nordtech" csoport írhatja
#  - \\10.1.100.20\PDF    : CUPS-PDF virtuális nyomtató Sambán át megosztva
# Futtatás: sudo bash 05_samba_cups.sh
# =============================================================================
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Rootként futtasd: sudo bash $0"; exit 1; }
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a                # a needrestart ne kérdezzen a szolgáltatások újraindításáról

SHARE=/srv/samba/kozos
GROUP=nordtech
SMB_USER=nordtech.felh                 # demó Samba-felhasználó
SMB_PW="Jelszo123!"

# --- 1. Telepítés -------------------------------------------------------------
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 install -y samba cups printer-driver-cups-pdf smbclient

# --- 2. Csoport, felhasználó és mappa jogosultságok ------------------------------
getent group "${GROUP}" >/dev/null || groupadd "${GROUP}"
id "${SMB_USER}" >/dev/null 2>&1 || useradd -m -s /usr/sbin/nologin -G "${GROUP}" "${SMB_USER}"
# saját könyvtár kell: a CUPS-PDF ide (~/PDF) menti a nyomtatott PDF-eket
[ -d "/home/${SMB_USER}" ] || mkhomedir_helper "${SMB_USER}"
# Samba-jelszó beállítása (külön adatbázis, nem a Linux jelszó)
printf '%s\n%s\n' "${SMB_PW}" "${SMB_PW}" | smbpasswd -s -a "${SMB_USER}"

mkdir -p "${SHARE}"
chown root:"${GROUP}" "${SHARE}"
chmod 2770 "${SHARE}"     # 2 = setgid: az új fájlok a csoportot öröklik; másnak nincs joga

# --- 3. CUPS: a PDF nyomtató legyen meg és legyen megosztva ------------------------
systemctl enable --now cups
lpstat -p PDF >/dev/null 2>&1 || \
    lpadmin -p PDF -E -v cups-pdf:/ -m lsb/usr/cups-pdf/CUPS-PDF_opt.ppd
lpadmin -p PDF -o printer-is-shared=true
cupsctl --share-printers || true   # szándékos: Ubuntu 22.04-en hibakóddal lép ki, de beállít; lent ellenőrizzük (lpstat)
# A cupsctl leállítja a CUPS-ot (Ubuntu 22.04-en "program error"-ral lép ki, a systemd csak
# később indítja újra), ezért kézzel újraindítjuk és megvárjuk, amíg válaszol; enélkül a
# cupsenable "server-error-internal-error" hibát adott.
systemctl restart cups
for _ in $(seq 1 20); do lpstat -r >/dev/null 2>&1 && break; sleep 1; done
cupsenable PDF && cupsaccept PDF

# --- 4. Samba konfiguráció ------------------------------------------------------------
[[ -f /etc/samba/smb.conf.orig ]] || cp /etc/samba/smb.conf /etc/samba/smb.conf.orig
cat > /etc/samba/smb.conf <<EOF
[global]
   workgroup = NORDTECH
   server string = LNX01 Samba
   security = user
   map to guest = never
   # nyomtatás a CUPS-on keresztül
   printing = cups
   printcap name = cups
   load printers = yes

[kozos]
   comment = NordTech kozos mappa
   path = ${SHARE}
   valid users = @${GROUP}
   read only = no
   create mask = 0660
   directory mask = 2770

[printers]
   comment = Nyomtatok (CUPS)
   path = /var/spool/samba
   printable = yes
   valid users = @${GROUP}
   browseable = yes
EOF
mkdir -p /var/spool/samba && chmod 1777 /var/spool/samba

# --- 5. Ellenőrzés és újraindítás --------------------------------------------------------
testparm -s >/dev/null                 # szintaxis-ellenőrzés
systemctl enable smbd nmbd
# előbb a CUPS, utána a Samba: az smbd induláskor kérdezi le a CUPS-tól a nyomtatólistát
systemctl restart cups
for _ in $(seq 1 20); do lpstat -r >/dev/null 2>&1 && break; sleep 1; done
systemctl restart smbd nmbd
systemctl is-active --quiet smbd || { echo "HIBA: az smbd nem indult el" >&2; exit 1; }
systemctl is-active --quiet cups || { echo "HIBA: a cups nem fut" >&2; exit 1; }
sleep 2
echo "=== Teszt ==="
smbclient -L //127.0.0.1 -U "${SMB_USER}%${SMB_PW}"
# shellcheck disable=SC2028  # a bash echo nem értelmezi a \ jelet, szándékos
echo 'Kész: \\10.1.100.20\kozos és a PDF nyomtató megosztva.'
echo "A PDF-ek helye a szerveren: /home/${SMB_USER}/PDF/"
