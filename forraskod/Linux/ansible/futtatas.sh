#!/usr/bin/env bash
# =============================================================================
# futtatas.sh – Ansible előkészítése és a playbook futtatása LNX01-en
# NEM rootként futtasd, hanem a saját felhasználóddal:  bash futtatas.sh
# Soha nem kérdez: a célgép jelszava a CEL_JELSZO változóból jön (alapértelmezés: a labor
# bemutató jelszava, mint a Windows-oldali Jelszo1); a helyi sudo jelszó: HELYI_JELSZO.
#   pl.  CEL_JELSZO='...' HELYI_JELSZO='...' bash futtatas.sh
# Feltétel: LNXCL01 (10.1.100.30) fut, és ugyanaz a felhasználónév létezik rajta.
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")"                   # az ansible.cfg ebből a mappából olvasódik
# Windowsról másolva (scp/USB) a mappa gyakran mindenki által írható; ilyenkor az Ansible
# biztonsági okból figyelmen kívül hagyja az ansible.cfg-t (és így az inventory-t is).
chmod go-w . 2>/dev/null || true      # szándékos: csak-olvasható mappán (pl. USB) nem hiba
export ANSIBLE_CONFIG="${PWD}/ansible.cfg"
export DEBIAN_FRONTEND=noninteractive
CEL=10.1.100.30
CEL_USER="${CEL_USER:-$USER}"          # célgép felhasználó (alapból ugyanaz)
CEL_JELSZO="${CEL_JELSZO:-Ab12345!}"   # labor bemutató jelszó (éles környezetben add meg kívülről)

# sudo: CEL_JELSZO esetén nem kérdez (a jelszót a szabványos bemeneten kapja)
sudo_() {
    if ! sudo -n true 2>/dev/null; then
        printf '%s\n' "${HELYI_JELSZO:-$CEL_JELSZO}" | sudo -S -p '' "$@"
    else
        sudo "$@"
    fi
}
APT=(apt-get -o DPkg::Lock::Timeout=600)

# 1. Ansible (és nem interaktív módban sshpass) telepítése a vezérlőgépre (LNX01)
command -v ansible-playbook >/dev/null || { sudo_ "${APT[@]}" update && sudo_ "${APT[@]}" install -y ansible; }
if ! command -v sshpass >/dev/null; then
    sudo_ "${APT[@]}" install -y sshpass
fi

# 2. SSH kulcspár (jelszó nélküli belépéshez), ha még nincs
[[ -f ~/.ssh/id_ed25519 ]] || ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519

# 3. A kliens elérhető-e (különben érthető hibaüzenettel állunk meg)
timeout 5 bash -c "</dev/tcp/${CEL}/22" 2>/dev/null \
    || { echo "HIBA: az LNXCL01 (${CEL}:22) nem érhető el – fut a gép, és lefutott rajta a 00_kliens_lnxcl01.sh?" >&2; exit 1; }

# 4. Nyilvános kulcs másolása a kliensre (csak ha a kulcsos belépés még nem működik)
if ! ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new "${CEL_USER}@${CEL}" true 2>/dev/null; then
    # sshpass -e: a jelszót a SSHPASS változóból veszi, így nem látszik a folyamatlistában
    SSHPASS="${CEL_JELSZO}" sshpass -e ssh-copy-id -o StrictHostKeyChecking=accept-new "${CEL_USER}@${CEL}"
fi

# 5. Kapcsolat teszt, majd a playbook
ansible linux_kliensek -m ping -u "${CEL_USER}"
# sudo jelszó ideiglenes, csak a felhasználó által olvasható vars-fájlban (nem a parancssorban)
VARS=$(mktemp)
trap 'rm -f "${VARS}"' EXIT
chmod 600 "${VARS}"
printf "ansible_become_pass: '%s'\n" "${CEL_JELSZO//\'/\'\'}" > "${VARS}"
ansible-playbook telepites.yml -u "${CEL_USER}" -e "@${VARS}"
