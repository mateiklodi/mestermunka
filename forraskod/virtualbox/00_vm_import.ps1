<#
  00_vm_import.ps1 – A NordTech prototípus 4 virtuális gépének automatikus létrehozása VirtualBoxban
  NordTech Kft. vizsgaremek – a gazdagépen (Windows) fut, rendszergazdai jog NEM kell.

  Mit csinál (minden lépés többször is futtatható; ami már kész, azt kihagyja):
    1. VirtualBox alapértelmezett gépmappa = $Cel (pl. <meghajtó>:\VMs) – a rendszermeghajtó kímélése
    2. NAT-hálózat ($NatHalo, pl. NT-NAT 10.0.3.0/24, DHCP) fix címekkel és SSH-porttovábbítással:
         LNX01   NAT-kártya: <háló>.4  -> 127.0.0.1:$SshPort
         LNXCL01 NAT-kártya: <háló>.5  -> 127.0.0.1:($SshPort+1)
    3. OVA-k importja: DC01 (Windows Server 2022), CL01 (Windows 10), LNX01 (Ubuntu)
    4. hálókártyák: 1. = belső hálózat ($BelsoHalo, a 10.1.100.0/24 szerver-VLAN), 2. = NAT-hálózat
    5. DC01: 2. virtuális lemez (50 GB, dinamikus) a Windows Server Backup-nak (05_backup.ps1 -> E:)
    6. LNXCL01: az LNX01 "alap" pillanatképéről készített csatolt (linked) klón (-KlonNelkul: kimarad,
       az indító a vendég-előkészítés UTÁN hívja újra, hogy a klón már SSH-képes legyen)
    7. RAM / vCPU beállítása (csak kikapcsolt gépen állítható; -Profil Teljes|Kicsi); minden VM 1 vCPU (2 vCPU-n Hyper-V NEM módban megálltak)

  Futtatás (PowerShell):
    powershell -ExecutionPolicy Bypass -File 00_vm_import.ps1 -OvaMappa '<az OVA-k mappája>'
  Próba-példány a működő gépek mellé:  ... -Utotag '-TESZT' -Cel '<meghajtó>:\VMs\teszt' -BelsoHalo NT-LAN-TESZT `
                                            -NatHalo NT-NAT-TESZT -NatCim 10.0.4 -SshPort 2233
  Napló: <Cel>\logs\00_vm_import.log ; hiba esetén nem nulla kilépési kód.
#>
param(
    [string]$OvaMappa  = '',                     # alap: a projekt gyökérmappájának szülője
    [string]$Cel       = '',   # alap: <a projekt gyökérmappájának meghajtója>\VMs
    [string]$Utotag    = '',                     # VM-név utótag (pl. -TESZT)
    [string]$BelsoHalo = 'NT-LAN',
    [string]$NatHalo   = 'NT-NAT',
    [string]$NatCim    = '10.0.3',               # a NAT-hálózat első három oktettje
    [int]   $SshPort   = 2223,                   # LNX01 SSH a gazdagépről; LNXCL01: +1
    [string]$OvaDC01   = 'Windows Server 2022 HU beallitva (Jelszo1).ova',
    [string]$OvaCL01   = 'Windows 10 Enterprise LTSC 32 (jelszó_ a).ova',
    [string]$OvaLNX01  = 'Ubuvizsga2025.ova',
    [ValidateSet('Teljes', 'Kicsi')]
    [string]$Profil    = 'Teljes',                # Kicsi: 8 GB RAM-os gazdagépre (az indító -Profil Auto ezt választja 24 GB alatt)
    [switch]$KlonNelkul,
    [switch]$NemAllitjaGepmappat                 # próba-példánynál ne írja át a globális gépmappát
)
$ErrorActionPreference = 'Stop'
function Find-VBoxManage {
    # a VirtualBox helye: a telepítő környezeti változója, a Program Files, végül a PATH
    foreach ($m in @($env:VBOX_MSI_INSTALL_PATH, (Join-Path $env:ProgramFiles 'Oracle\VirtualBox'))) {
        if ($m -and (Test-Path (Join-Path $m 'VBoxManage.exe'))) { return (Join-Path $m 'VBoxManage.exe') } }
    $c = Get-Command VBoxManage.exe -ErrorAction SilentlyContinue; if ($c) { return $c.Source }
    return $null
}
# Alapértékek a szkript helyéhez képest (bármely gépen, bármely meghajtón, bármely mappanévvel): <projekt gyökérmappája>\forraskod\virtualbox
$Gyoker = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path          # a projekt gyökérmappája (klónozva: mestermunka, zipként letöltve: mestermunka-main)
$Szulo  = Split-Path $Gyoker                                            # ide kerülnek az OVA-k és a teszt_kimenetek
if (-not $OvaMappa) { $OvaMappa = $Szulo }
if (-not $Cel) { $Cel = Join-Path (Split-Path $Gyoker -Qualifier) 'VMs' }
$VB = Find-VBoxManage
if (-not $VB) { Write-Host 'HIBA: nem található a VBoxManage.exe – telepítsd a VirtualBox 7.x-et (https://www.virtualbox.org).' -ForegroundColor Red; exit 2 }

New-Item -ItemType Directory -Force -Path (Join-Path $Cel 'logs'), (Join-Path $Cel 'tmp') | Out-Null
$env:TEMP = Join-Path $Cel 'tmp'; $env:TMP = $env:TEMP      # az import ideiglenes fájljai se kerüljenek a C:-re
$Naplo = Join-Path $Cel 'logs\00_vm_import.log'
function Write-Naplo([string]$Uzenet) {
    $Sor = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Uzenet"
    Add-Content -Path $Naplo -Value $Sor -Encoding UTF8
    Write-Host $Sor
}
# VBoxManage hívása: a kimenet a naplóba megy, nem nulla kilépési kódnál kivétel
function Invoke-VBox {
    $ElozoEAP = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # a folyamatjelző a stderr-re ír
    $Kimenet = & $VB @args 2>&1 | ForEach-Object { "$_" } | Out-String
    $Kod = $LASTEXITCODE; $ErrorActionPreference = $ElozoEAP
    Add-Content -Path $Naplo -Value $Kimenet -Encoding UTF8
    if ($Kod -ne 0) { throw "VBoxManage $($args -join ' ') -> kód $Kod`n$Kimenet" }
    return $Kimenet
}
function Test-Vm([string]$Nev) { [bool]((& $VB list vms) -match "^`"$([regex]::Escape($Nev))`" ") }
function Test-Fut([string]$Nev) { [bool]((& $VB list runningvms) -match "^`"$([regex]::Escape($Nev))`" ") }

$DC = "DC01$Utotag"; $CL = "CL01$Utotag"; $LX = "LNX01$Utotag"; $LC = "LNXCL01$Utotag"
# Erőforrások: 32 GB RAM / 6 fizikai mag gazdagépre méretezve. A vCPU-k összege (4) nem lépi túl a
# fizikai magok számát, mert Hyper-V (NEM) módban a túlfoglalás a vendégek lefagyásához vezetett.
$Gepek = [ordered]@{
    $DC = @{ Ova = $OvaDC01;  Ram = 6144; Cpu = 1 }   # 1 vCPU: 2 vCPU-n Hyper-V (NEM) módban a vendég 15–29 percre megállt (TM catch-up lag)
    $CL = @{ Ova = $OvaCL01;  Ram = 3072; Cpu = 1 }
    $LX = @{ Ova = $OvaLNX01; Ram = 4096; Cpu = 1 }   # 1 vCPU: 2 vCPU-n Hyper-V (NEM) módban TSC-eltérés és befagyás volt
    $LC = @{ Ova = $null;     Ram = 2048; Cpu = 1 }   # klón az LNX01-ről
}
if ($Profil -eq 'Kicsi') {
    # 8 GB RAM-os gazdagép: mind 1 vCPU; az indító páronként futtatja őket (egyszerre egy szerver + kliens pár, vagy a két
    # szerver a kereszt-ellenőrzéshez), a többi gép közben nem fut (a Windows gépek szabályosan leállnak, H046): egyszerre legfeljebb 3072 + 1536 = 4608 MB fut
    $Gepek[$DC].Ram = 3072; $Gepek[$CL].Ram = 1536; $Gepek[$LX].Ram = 1536; $Gepek[$LC].Ram = 1024
    foreach ($k in @($Gepek.Keys)) { $Gepek[$k].Cpu = 1 }
}

# 1. Gépmappa a D:-n
if (-not $NemAllitjaGepmappat) {
    Invoke-VBox setproperty machinefolder $Cel | Out-Null
    Write-Naplo "Gépmappa: $Cel"
}

# 2. NAT-hálózat + fix címek + SSH-porttovábbítás
if (-not ((& $VB natnetwork list) -match "Name:\s+$([regex]::Escape($NatHalo))\s*$")) {
    Invoke-VBox natnetwork add --netname $NatHalo --network "$NatCim.0/24" --enable --dhcp on | Out-Null
    Write-Naplo "$NatHalo hálózat létrehozva ($NatCim.0/24)"
}
# A fix címekhez (dhcpserver modify --fixed-address) a NAT-hálózatnak saját DHCP-szerver objektum kell; a
# 'natnetwork add --dhcp on' ezt nem hozza létre (a régebben létrehozott hálózatoknál megvan).
if (-not ((& $VB list dhcpservers) -match "NetworkName:\s+$([regex]::Escape($NatHalo))\s*$")) {
    Invoke-VBox dhcpserver add "--network=$NatHalo" "--server-ip=$NatCim.3" --netmask=255.255.255.0 `
        "--lower-ip=$NatCim.4" "--upper-ip=$NatCim.254" --enable | Out-Null
    Write-Naplo "$NatHalo DHCP-szerver létrehozva ($NatCim.3, tartomány .4–.254)"
}
$NatLista = (& $VB natnetwork list) -join "`n"
foreach ($Sz in @(@("ssh$($LX.ToLower())", $SshPort, "$NatCim.4"), @("ssh$($LC.ToLower())", ($SshPort + 1), "$NatCim.5"))) {
    if ($NatLista -notmatch "\[127\.0\.0\.1\]:$($Sz[1]):") {          # a host-port már foglalt -> kész
        Invoke-VBox natnetwork modify --netname $NatHalo --port-forward-4 "$($Sz[0]):tcp:[127.0.0.1]:$($Sz[1]):[$($Sz[2])]:22" | Out-Null
        Write-Naplo "Porttovábbítás: 127.0.0.1:$($Sz[1]) -> $($Sz[2]):22"
    }
}

# 3-4. Import + hálókártyák
foreach ($Nev in $DC, $CL, $LX) {
    if (Test-Vm $Nev) { Write-Naplo "$Nev már létezik – import kihagyva"; continue }
    $Ova = Join-Path $OvaMappa $Gepek[$Nev].Ova
    if (-not (Test-Path $Ova)) { throw "Hiányzó OVA: $Ova" }
    $Kezd = Get-Date
    Write-Naplo "$Nev import indul: $Ova"
    Invoke-VBox import $Ova --vsys 0 --vmname $Nev --basefolder $Cel | Out-Null
    Write-Naplo "$Nev import kész ($([int]((Get-Date) - $Kezd).TotalSeconds) s)"
}
function Set-Halo([string]$Nev) {
    # futó vagy mentett (Kicsi: savestate) gépen a hálózat nem állítható – az már be van állítva
    if ((Test-Fut $Nev) -or ((& $VB showvminfo $Nev --machinereadable) -match '^VMState="saved"')) { return }
    Invoke-VBox modifyvm $Nev --nic1 intnet --intnet1 $BelsoHalo --nicpromisc1 allow-all --cableconnected1 on `
        --nic2 natnetwork --nat-network2 $NatHalo --cableconnected2 on --audio-enabled off | Out-Null
    # CL01 (32 bites Windows 10): a 82540EM kártyán a vendég E1G60I32 illesztője Hyper-V (NEM) alatt megszakítás-vihart
    # okozott, a gép befagyott (mért: 1536 MB 2/4, 2048 MB 2/3 indításból); 82545EM-mel 5/5 hibátlan. A Windows új nevet
    # ad a kártyáknak (pl. Ethernet 3/4), ezért a 07_cl01_join a belső kártyát MAC-cím alapján keresi (-BelsoMac).
    # CL01-K16 15:33 fagyás (7.1.16, NEM): e1000 IRQ 16/17 rirr=1 (elveszett EOI), IF=0-val pörgő vendég; gyanú a Hyper-V
    # paravirt felület (lusta EOI) – ezért a CL01-en minimal paravirt szolgáltató. Felülírható: $env:NT_CL_PARAVIRT (pl. none).
    if ($Nev -eq $CL) { $pv = if ($env:NT_CL_PARAVIRT) { $env:NT_CL_PARAVIRT } else { 'minimal' }
        Invoke-VBox modifyvm $Nev --nictype1 82545EM --nictype2 82545EM --paravirtprovider $pv | Out-Null; Write-Naplo "$Nev : paravirt szolgáltató = $pv" }
}
foreach ($Nev in $DC, $CL, $LX) { Set-Halo $Nev }
Invoke-VBox dhcpserver modify "--network=$NatHalo" "--vm=$LX" --nic=2 "--fixed-address=$NatCim.4" | Out-Null

# 5. DC01 mentési lemez
$Lemez = Join-Path $Cel "$DC\backup.vdi"
if (-not (Test-Path $Lemez)) {
    Invoke-VBox createmedium disk --filename $Lemez --size 51200 --format VDI --variant Standard | Out-Null
    Write-Naplo "Mentési lemez létrehozva: $Lemez"
}
$Info = & $VB showvminfo $DC --machinereadable
if (-not ($Info -match 'backup\.vdi')) {
    $Vezerlo = ($Info | Select-String '^storagecontrollername0="(.+)"').Matches[0].Groups[1].Value
    Invoke-VBox storageattach $DC --storagectl $Vezerlo --port 1 --device 0 --type hdd --medium $Lemez | Out-Null
    Write-Naplo "Mentési lemez csatolva: $DC ($Vezerlo, port 1)"
}

# 5/b. Üres DVD-meghajtók a vendég-előkészítő ISO-knak (futó gépre nem csatolható új):
#      DC01: 2 db (VirtualBox GA-ISO + saját telepítő ISO), LNX01: 1 db
foreach ($Sz in @(@($DC, 2), @($LX, 1))) {
    $Nev = $Sz[0]; if ((Test-Fut $Nev) -or ((& $VB showvminfo $Nev --machinereadable) -match '^VMState="saved"')) { continue }
    $Info = & $VB showvminfo $Nev --machinereadable
    $Van = @($Info | Select-String '^"[^"]+-\d+-\d+"="(emptydrive|.+\.iso)"').Count
    $Vezerlo = ($Info | Select-String '^storagecontrollername0="(.+)"').Matches[0].Groups[1].Value
    for ($Port = 3; $Van -lt $Sz[1]; $Port++) {
        if ($Info -match "^`"$([regex]::Escape($Vezerlo))-$Port-0`"=") { continue }   # a port foglalt
        Invoke-VBox storageattach $Nev --storagectl $Vezerlo --port $Port --device 0 --type dvddrive --medium emptydrive | Out-Null
        Write-Naplo "$Nev : üres DVD-meghajtó hozzáadva ($Vezerlo, port $Port)"; $Van++
    }
}

# 6. LNXCL01 = csatolt klón az LNX01 "alap" pillanatképéről
if (-not (Test-Vm $LC)) {
    if ($KlonNelkul) {
        Write-Naplo "$LC klón most kimarad (-KlonNelkul)"
    } else {
        if (Test-Fut $LX) { throw "$LX fut – a klónozás előtt szabályosan le kell állítani" }
        if (-not ((& $VB snapshot $LX list 2>&1) -match 'alap')) {
            Invoke-VBox snapshot $LX take alap --description 'NordTech: Ubuntu az LNXCL01 klónhoz' | Out-Null
        }
        Invoke-VBox clonevm $LX --snapshot alap --options link --name $LC --basefolder $Cel --register | Out-Null
        Invoke-VBox modifyvm $LC --macaddress1 auto --macaddress2 auto | Out-Null
        Set-Halo $LC
        Write-Naplo "$LC klón létrehozva"
    }
}
if (Test-Vm $LC) {
    Invoke-VBox dhcpserver modify "--network=$NatHalo" "--vm=$LC" --nic=2 "--fixed-address=$NatCim.5" | Out-Null
    # A futó DHCP-szerver a fix címet magától nem olvassa újra: a klón ilyenkor dinamikus címet kapott (bizonyíték:
    # NT-NAT-*-Dhcpd.log, 10.0.4.14 a .5 helyett), és a .5-re mutató SSH-porttovábbítás nem ért célba. Újraindítjuk.
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $k = & $VB dhcpserver restart "--network=$NatHalo" 2>&1 | ForEach-Object { "$_" } | Out-String; $kod = $LASTEXITCODE; $ErrorActionPreference = $e
    Write-Naplo "$NatHalo DHCP-szerver újraindítva a fix címek miatt$(if ($kod -ne 0) { " (nem futott: $($k.Trim()))" })"
}

# 7. RAM / vCPU (csak kikapcsolt gépen állítható)
foreach ($Nev in $Gepek.Keys) {
    if (-not (Test-Vm $Nev)) { continue }
    if (Test-Fut $Nev) { Write-Naplo "$Nev fut – RAM/vCPU változatlan"; continue }
    # Kicsi profil: a már telepített pár mentett állapotban van (a klón létrehozásakor), ilyenkor nem állítható
    if ((& $VB showvminfo $Nev --machinereadable) -match '^VMState="saved"') { Write-Naplo "$Nev mentett állapotban – RAM/vCPU változatlan"; continue }
    Invoke-VBox modifyvm $Nev --memory $Gepek[$Nev].Ram --cpus $Gepek[$Nev].Cpu | Out-Null
    Write-Naplo "$Nev : $($Gepek[$Nev].Ram) MB RAM, $($Gepek[$Nev].Cpu) vCPU (profil: $Profil)"
}
Write-Naplo 'KÉSZ. Következő: 01_telepites_indito.ps1 (vendég-előkészítés, szkriptek bemásolása, telepítés)'
exit 0
