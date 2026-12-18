<#
  01_telepites_indito.ps1 – A NordTech prototípus TELJES telepítése a gazdagépről, egyetlen paranccsal
  NordTech Kft. vizsgaremek – Windows gazdagép, VirtualBox 7.x, rendszergazdai jog NEM kell.

    powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\01_telepites_indito.ps1

  Lépések (mindegyik időkorláttal, időbélyeges naplóval; ami már kész, azt kihagyja – többször futtatható):
    1. VM-ek létrehozása, ha hiányoznak (00_vm_import.ps1)
    2. DC01 + LNX01 indítása, vendég-előkészítés, ha kell (kézi lépés nélkül, a konzolra gépelve):
         DC01 : VirtualBox Guest Additions telepítése a VBoxGuestAdditions.iso-ról (guestcontrol-hoz)
         LNX01: openssh-server + a labor SSH-kulcsa egy generált ISO-ról (SSH-vezérléshez)
    3. LNXCL01 klón létrehozása az előkészített LNX01-ről (ha még nincs)
    4. szkriptek bemásolása: forraskod\windows + adatbazis -> DC01, a 07_cl01_join.ps1 -> CL01; forraskod\linux + adatbazis -> LNX01, LNXCL01
    5. DC01: windows\00_telepites_mind.ps1 (SYSTEM ütemezett feladatként, újraindításokon át) és
       LNX01: linux\00_mind.sh – párhuzamosan; a napló (C:\nt_logs\allapot.txt, /var/log/nordtech/allapot.txt) alapján várunk
    6. CL01: windows\07_cl01_join.ps1 (tartományba léptetés), majd a GPO-s Chrome-telepítés ellenőrzése
    7. LNXCL01: linux\00_kliens_lnxcl01.sh; LNX01: linux\ansible\futtatas.sh
    8. 15. lépés: a T101–T109 tesztek (02_tesztek.ps1); 16. lépés (csak sikeres futás után): a telepítés és a tesztek
       idejére tiltott automatikus frissítés visszaengedése a vendégeken (frissítést nem indít)
    9. összesítő tábla (lépés, idő, eredmény); hiba esetén nem nulla kilépési kód
  Profil: -Profil Auto|Teljes|Kicsi – 24 GB RAM alatt a Kicsi profil páronként fut (Windows-pár, Linux-pár, kereszt-ellenőrzés; a többi gép közben nem fut).

  Jelszavak: a demó jelszavak paraméterként adhatók meg (alapértelmezés: a labor bemutató jelszavai,
  ugyanazok, mint a többi szkriptben).
#>
param(
    [string]$OvaMappa      = '',                  # alap: a projekt gyökérmappájának szülője
    [string]$Cel           = '',   # alap: <a projekt gyökérmappájának meghajtója>\VMs
    [string]$Utotag        = '',
    [string]$BelsoHalo     = 'NT-LAN',
    [string]$NatHalo       = 'NT-NAT',
    [string]$NatCim        = '10.0.3',
    [int]   $SshPort       = 2223,
    [string]$WinJelszo     = 'Jelszo1',          # DC01 Rendszergazda (helyi, majd NORDTECH\Rendszergazda)
    [string]$ClHelyiFelh   = 'Rendszergazda',    # CL01 helyi rendszergazda a tartományba lépés előtt
    [string]$ClHelyiJelszo = 'a',
    [string]$LinuxFelh     = 'rendszergazda',
    [string]$LinuxJelszo   = 'Ab12345!',
    [string]$NaploMappa    = '',  # alap: <szülő>\teszt_kimenetek
    [string]$OvaDC01       = 'Windows Server 2022 HU beallitva (Jelszo1).ova',
    [string]$OvaCL01       = 'Windows 10 Enterprise LTSC 32 (jelszó_ a).ova',
    [string]$OvaLNX01      = 'Ubuvizsga2025.ova',
    [switch]$CsakEllenorzes,                     # csak az előfeltételeket ellenőrzi, semmit nem hoz létre
    [switch]$NemTesztel,                         # a tesztek kihagyása (Teljes: 15. lépés; Kicsi: 12/b, 15, 15/d); a 16. lépés (frissítés visszaengedése) ekkor is lefut
    [switch]$NemAllitjaGepmappat,
    [ValidateSet('Auto', 'Teljes', 'Kicsi')]
    [string]$Profil        = 'Auto'              # Auto: >= 24 GB RAM -> Teljes, kevesebb -> Kicsi (8 GB-os gazdagép, fázisos futás)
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
if (-not $NaploMappa) { $NaploMappa = Join-Path $Szulo 'teszt_kimenetek' }
$VB = Find-VBoxManage
if (-not $VB) { Write-Host 'HIBA: nem található a VBoxManage.exe – telepítsd a VirtualBox 7.x-et (https://www.virtualbox.org).' -ForegroundColor Red; exit 2 }
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false     # az ssh/VBoxManage UTF-8 kimenete helyesen jöjjön át
$DC = "DC01$Utotag"; $CL = "CL01$Utotag"; $LX = "LNX01$Utotag"; $LC = "LNXCL01$Utotag"
$GepRam = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
if ($Profil -eq 'Auto') { $Profil = if ($GepRam -ge 24) { 'Teljes' } else { 'Kicsi' } }
# Kicsi: egyszerre egy pár fut (DC01 + CL01, majd LNX01 + LNXCL01, végül DC01 + LNX01), a többi gép közben nem fut
$Kicsi = ($Profil -eq 'Kicsi')
$Tartalek = if ($Kicsi) { 512 } else { 1024 }      # MB szabad RAM a VM igényén felül, induláskor
Write-Host "Profil: $Profil (fizikai RAM: $GepRam GB)"

# ---------------- Előfeltételek (mielőtt bármit létrehozna) ----------------
# Hiba esetén érthető üzenet és kilépési kód 2; -CsakEllenorzes esetén itt véget ér.
function Test-Elofeltetelek {
    $h = @(); $f = @()
    $v = (& $VB --version 2>$null | Select-Object -First 1)
    if ($v -match '^(\d+)\.(\d+)') { if ([int]$Matches[1] -lt 7) { $h += "VirtualBox $v túl régi: 7.0 vagy újabb kell" } else { Write-Host "VirtualBox: $v ($VB)" } }
    else { $h += "a VBoxManage nem ad verziót ($VB)" }
    $vmek = (& $VB list vms) -join ' '
    $hianyzo = @($DC, $CL, $LX) | Where-Object { $vmek -notmatch "`"$_`"" }
    if ($hianyzo) {
        # csak akkor kell OVA és lemezhely, ha valamelyik VM még nincs meg
        foreach ($o in $OvaDC01, $OvaCL01, $OvaLNX01) {
            if (Test-Path (Join-Path $OvaMappa $o)) { Write-Host "OVA megvan: $(Join-Path $OvaMappa $o)" }
            else { $h += "hiányzik az OVA: '$o' – másold ide: $OvaMappa (vagy add meg: -OvaMappa <mappa>, ill. -OvaDC01/-OvaCL01/-OvaLNX01 <fájlnév>)" } }
        $mh = Split-Path $Cel -Qualifier; $szabad = [math]::Round((Get-PSDrive $mh.TrimEnd(':')).Free / 1GB)
        if ($szabad -lt 80) { $h += "kevés a szabad hely a $mh meghajtón: $szabad GB (legalább 80 GB kell a négy VM-hez; másik cél: -Cel <mappa>)" }
        else { Write-Host "Szabad hely a $mh meghajtón: $szabad GB (kell: 80 GB)" }
    } else { Write-Host "A VM-ek már megvannak ($DC, $CL, $LX): OVA és lemezhely-ellenőrzés kihagyva" }
    $ram = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
    $szabadRam = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1)
    if ($Kicsi) {
        # Kicsi profil: egyszerre legfeljebb DC01 3072 + CL01 1536 (vagy DC01 + LNX01 1536) = 4608 MB fut
        if ($ram -lt 8) { $h += "fizikai RAM: $ram GB – a Kicsi profilhoz is legalább 8 GB kell" }
        else { Write-Host "RAM: $ram GB fizikai, $szabadRam GB szabad (Kicsi profil: egyszerre legfeljebb kb. 4,6 GB a VM-eknek)" }
        if ($szabadRam -lt 5.5) { $f += "most csak $szabadRam GB szabad RAM van (a Kicsi profil egyszerre kb. 4,6 GB-ot kér): zárj be más programokat (böngésző, Packet Tracer)" }
    } else {
        if ($ram -lt 24) { $h += "fizikai RAM: $ram GB – a négy VM együtt kb. 15 GB-ot kér, ehhez legalább 24 GB kell (32 GB ajánlott); kevesebb RAM-hoz: -Profil Kicsi" }
        else { Write-Host "RAM: $ram GB fizikai, $szabadRam GB szabad (a VM-ek együtt: 15 GB)" }
        if ($szabadRam -lt 16) { $f += "most csak $szabadRam GB szabad RAM van (a VM-ek együtt 15 GB-ot kérnek): zárj be más programokat, különben lassú lesz / lapozni fog" }
    }
    # a rendszermeghajtó (C:) szabad helye: a VirtualBox és a Windows ide ír (lapozófájl, felhasználói TEMP); a VM-ek és a futás ideiglenes fájljai a -Cel alá kerülnek
    $rsz = [math]::Round((Get-PSDrive $env:SystemDrive.TrimEnd(':')).Free / 1GB, 1); if ($rsz -lt 5) { $f += "a rendszermeghajtón ($env:SystemDrive) csak $rsz GB szabad (legalább 5 GB ajánlott)" } else { Write-Host "Szabad hely a rendszermeghajtón ($env:SystemDrive): $rsz GB" }
    # VirtualBox bug #22175: a 7.1.10 előtti VBoxManage a 'guestcontrol run' végén összeomolhat; az indító ezt kezeli (jelölőfájl)
    $vv = ((& $VB --version) -replace '[^\d\.].*$', ''); if ([version]$vv -lt [version]'7.1.10') { Write-Host "FIGYELMEZTETÉS: VirtualBox $vv – a 7.1.10 előtti VBoxManage a 'guestcontrol run' végén összeomolhat (bug #22175); az indító ezt kezeli, de javasolt a frissítés" -ForegroundColor Yellow }
    $mag = [Environment]::ProcessorCount
    $kellMag = if ($Kicsi) { 2 } else { 6 }
    if ($mag -lt $kellMag) { $f += "logikai magok: $mag ($kellMag ajánlott; a VM-ek együtt $(if ($Kicsi) { 'egyszerre legfeljebb 2' } else { '4' }) vCPU-t kapnak)" } else { Write-Host "Logikai magok: $mag" }
    foreach ($x in 'ssh.exe', 'scp.exe', 'ssh-keygen.exe') { if (-not (Get-Command $x -ErrorAction SilentlyContinue)) { $h += "hiányzik a(z) $x – kapcsold be az OpenSSH-klienst (Gépház > Alkalmazások > Választható szolgáltatások)" } }
    $hv = (Get-CimInstance Win32_ComputerSystem).HypervisorPresent
    Write-Host "Hyper-V / hipervizor jelen: $hv (ha igen, a VirtualBox lassabb NEM módban fut, de működik)"
    $f | ForEach-Object { Write-Host "FIGYELMEZTETÉS: $_" -ForegroundColor Yellow }
    if ($h) { $h | ForEach-Object { Write-Host "ELŐFELTÉTEL HIBA: $_" -ForegroundColor Red }; exit 2 }
    Write-Host 'Előfeltételek rendben.' -ForegroundColor Green
}
# a teljes konzolkimenet fájlba – már az előfeltétel-ellenőrzéstől (hibás kilépésnél is: a folyamat végén lezárul)
New-Item -ItemType Directory -Force -Path $NaploMappa | Out-Null
$Konzol = Join-Path $NaploMappa ("konzol$Utotag`_" + (Get-Date -Format 'yyyyMMdd_HHmmss') + '.txt')
try { Start-Transcript -Path $Konzol -Force | Out-Null } catch { Write-Host "FIGYELMEZTETÉS: a konzol-napló nem indult: $_" }
Test-Elofeltetelek
if ($CsakEllenorzes) { exit 0 }
$PortLX = $SshPort; $PortLC = $SshPort + 1
$Tmp     = Join-Path $Cel 'tmp'                                        # minden ideiglenes fájl a $Cel alatt (nem a C:-n)
$Kulcs   = Join-Path $Cel 'labkey\nordtech_lab'
New-Item -ItemType Directory -Force -Path $Tmp, (Split-Path $Kulcs), $NaploMappa | Out-Null
$env:TEMP = $Tmp; $env:TMP = $Tmp          # az Add-Type fordítás, az ISO-készítés és a gyermekfolyamatok se írjanak a C:-re
$Bely    = Get-Date -Format 'yyyyMMdd_HHmmss'
$Naplo   = Join-Path $NaploMappa "indito$Utotag`_$Bely.log"
$Osszes  = New-Object System.Collections.ArrayList
$Hibas   = $false
$script:NaploVeszett = 0

function Write-Naplo([string]$s) {
    $sor = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $s"
    # a naplót más program (vírusirtó, figyelő) épp olvashatja: rövid ismétlés, a futást nem állítja le (mért: K16, 2026-12-14)
    Add-NaploSzoveg $sor
    Write-Host $sor
}
# naplóba írás ismétléssel (a vírusirtó/olvasó több mp-ig is fogva tarthatja: mért 1,5 s felett, 2026-12-14 15:59); 10 s után a sor kimarad, számolva
function Add-NaploSzoveg([string]$Szoveg) {
    for ($p = 1; $p -le 20; $p++) { try { Add-Content -Path $Naplo -Value $Szoveg -Encoding UTF8 -ErrorAction Stop; return } catch { Start-Sleep -Milliseconds 500 } }
    $script:NaploVeszett++
}
# Egy lépés: időmérés, naplózás; hiba esetén a további lépések kimaradnak
function Invoke-Lepes([string]$Nev, [int]$VartPerc, [scriptblock]$Blokk) {
    if ($script:Hibas) { [void]$Osszes.Add([pscustomobject]@{ Lepes = $Nev; Ido = '-'; Eredmeny = 'KIMARADT' }); return }
    $s = Get-Date; Write-Naplo "INDUL  $Nev (várt: ~$VartPerc perc)"; $script:AktLepes = $Nev; $script:ResetLepes = 0
    try {
        # a CL01 valódi fagyásánál a Restore-Cl a 07 előtti pillanatképre állítja vissza a klienst és CLVISSZA-t dob:
        # a 11. lépés (07_cl01_join), majd – ha ez egy későbbi lépés – maga a lépés fut újra (lépésenként legfeljebb 2×)
        $l11Ujra = $false
        while ($true) {
            try {
                if ($l11Ujra) { Write-Naplo "       előtte a 11. lépés újra: $(& $L11)"; $l11Ujra = $false }
                $msg = & $Blokk; break }
            catch { if ($_.Exception.Message -notmatch '^CLVISSZA:') { throw }
                Write-Naplo "       $Nev újrafuttatása a $CL visszaállítása után ($($script:ResetLepes)/2)"
                $l11Ujra = -not [object]::ReferenceEquals($Blokk, $L11) } }
        $mp = [int]((Get-Date) - $s).TotalSeconds
        $lassu = if ($mp -gt 2 * 60 * $VartPerc) { ' – LASSÚ (a várt idő kétszerese felett)' } else { '' }
        Write-Naplo "KÉSZ   $Nev – $mp s, OK $msg$lassu"
        [void]$Osszes.Add([pscustomobject]@{ Lepes = $Nev; Ido = "$mp s"; Eredmeny = "OK $msg$lassu" })
    } catch {
        $mp = [int]((Get-Date) - $s).TotalSeconds
        Write-Naplo "HIBA   $Nev – $mp s: $($_.Exception.Message)"
        Write-Naplo "       hely: $($_.InvocationInfo.ScriptLineNumber). sor: $($_.InvocationInfo.Line.Trim())`r`n$($_.ScriptStackTrace)"
        [void]$Osszes.Add([pscustomobject]@{ Lepes = $Nev; Ido = "$mp s"; Eredmeny = "HIBA: $($_.Exception.Message.Trim() -replace '\s*\r?\n\s*', ' | ')" })
        $script:Hibas = $true
    }
}
function Invoke-VBox {
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $k = Invoke-VBoxIdo 3600 @($args | ForEach-Object { $_ }); $kod = $LASTEXITCODE; $ErrorActionPreference = $e   # tömb-argumentum (pl. scancode-lista) elemenként, mint a natív hívásnál
    if ($kod -ne 0) { throw "VBoxManage $($args[0..2] -join ' ') -> $kod : $($k.Trim())" }
    return $k
}
# Kemény időkorlátos VBoxManage-hívás: befagyott vendégnél a guestcontrol saját --timeout-ja nem érvényesül, a hívás
# korlát nélkül blokkolt (mért: 2026-12-13, CL01-KICSI, 19 perc csend). Lejáratkor a folyamatot leállítjuk, naplózunk, kód 124.
function Invoke-VBoxIdo([int]$Mp, [string[]]$A, [string]$FigyVm = '') {
    $si = New-Object Diagnostics.ProcessStartInfo $VB
    $si.Arguments = ($A | ForEach-Object { if ($_ -eq '' -or $_ -match '[\s"]') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
    $si.UseShellExecute = $false; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true; $si.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($si); $o = $p.StandardOutput.ReadToEndAsync(); $h = $p.StandardError.ReadToEndAsync()
    # hosszú vendéghívásnál ($FigyVm): 60 s-onként folyamatsor + befagyás-figyelés (CL01-K16 15:33: 25 percig néma várakozás volt)
    $kzd = Get-Date; $hat = $kzd.AddSeconds($Mp); $ut = $kzd
    try {
        while (-not $p.WaitForExit(5000)) {
            if ((Get-Date) -ge $hat) {
                Write-Naplo "IDŐKORLÁT: VBoxManage $($A[0..2] -join ' ') $Mp s alatt sem tért vissza – leállítva (befagyott vendég?)"
                $global:LASTEXITCODE = 124; return "IDŐKORLÁT ($Mp s): VBoxManage $($A[0..2] -join ' ')" }
            if ($FigyVm -and ((Get-Date) - $ut).TotalSeconds -ge 60) {
                Write-Naplo "   ... folyamatban: $($script:AktLepes) – $FigyVm guestcontrol $($A[2]) ($([int]((Get-Date) - $kzd).TotalSeconds) / $Mp s)"; $ut = Get-Date
                Test-Befagyas }
        }
    } finally { if (-not $p.HasExited) { try { $p.Kill() } catch { } } }   # szándékos: közben kiléphetett
    $p.WaitForExit(); $global:LASTEXITCODE = $p.ExitCode; return ($o.Result + $h.Result)
}
function Test-Vm([string]$n)  { [bool]((& $VB list vms) -match "^`"$([regex]::Escape($n))`" ") }
function Test-Fut([string]$n) { [bool]((& $VB list runningvms) -match "^`"$([regex]::Escape($n))`" ") }
function Get-SzabadMb { [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes }
# Indítás előtt kemény RAM-ellenőrzés: szabad RAM >= a VM RAM-ja + tartalék; ha nincs, legfeljebb 3 percig vár, utána HIBA (nem indít)
function Start-Vm([string]$n) {
    if (Test-Fut $n) {
        # már fut (pl. újrafuttatáskor): csak akkor OK, ha él is (30 s: vCPU-pihenőidő nő vagy a VBox.log ír) – K17 19:36
        if (Test-Halad $n) { Write-Naplo "$n már fut és él"; return }
        Write-Naplo "$n fut, de nem válaszol (valószínűleg befagyott) – feloldás pause/resume-mal"
        if (Resolve-Elakadas $n 'Start-Vm: már futott, nem válaszolt') { return }
        Save-FagyasBizonyitek $n (Join-Path $NaploMappa "FAGYAS_$n`_$(Get-Date -Format HHmmss)")
        throw "BEFAGYAS: $n fut, de nem válaszol, és a pause/resume sem segített – teendő: VBoxManage controlvm $n poweroff, majd az indító újrafuttatása"
    }
    $kell = [int]((& $VB showvminfo $n --machinereadable | Select-String '^memory=(\d+)').Matches[0].Groups[1].Value) + $Tartalek
    $h = (Get-Date).AddSeconds(180)
    while (($sz = Get-SzabadMb) -lt $kell) {
        if ((Get-Date) -gt $h) { throw "$n nem indul: kevés a szabad RAM ($sz MB, kell: $kell MB = VM + $Tartalek MB tartalék) – zárj be más programokat" }
        Write-Naplo "$n : várakozás szabad RAM-ra ($sz / $kell MB)"; Start-Sleep -Seconds 15
    }
    Invoke-VBox startvm $n --type headless | Out-Null
    $script:NaploKezd.Remove($n)   # visszatöltéskor új VBox.log indul: a fagyásfigyelés alapja újraszámolódik
    # utólagos ellenőrzés: a VM tényleg "running" lett (a startvm sikeres kódja után is elhalhat, pl. kevés RAM)
    $h2 = (Get-Date).AddSeconds(60); while (-not (Test-Fut $n)) { if ((Get-Date) -gt $h2) { throw "$n a startvm után 60 s-mal sem fut" }; Start-Sleep -Seconds 3 }
    Write-Naplo "$n elindítva és fut (szabad RAM indítás előtt: $sz MB, kell: $kell MB)"
}
# Várakozás feltételre, időkorláttal; legalább percenként haladási sor a naplóba (látszódjon, hogy nem fagyott le)
# Befagyás-figyelés: a VirtualBox a vendég életjelét (GA heartbeat) figyeli, és a VBox.log-ba írja, ha kiesik
# ("Guest seems to be unresponsive"), majd ha visszatér ("Guest is alive"). Ha egy futó VM utolsó ilyen sora
# legalább 5 perce "unresponsive", a várakozás nem folytatódik csendben: képernyőkép és BEFAGYAS-hiba.
$script:Kiesve = @{}; $script:Lapoz = 0; $script:NaploKezd = @{}
# Elakadás-feloldás (Hyper-V NEM mód, 1 vCPU): mért elakadásoknál egy szintvezérelt megszakítás (IOAPIC rirr=1) nyugtázatlan
# maradt, a vCPU 100%-on pörgött, nem pihent. Kíméletes feloldás: pause -> 2 s -> resume (legfeljebb 3x), utána 30 s figyelés.
# "Halad" a gép: leállt, vagy a vCPU pihenőideje (/TM/CPU/00/cNsHalted) 10 s alatt nőtt. Poweroff-ot nem csinál.
$script:FeloldDb = 0; $script:FeloldOk = 0; $script:ResetDb = 0; $script:ResetLepes = 0; $script:AktLepes = ''
# Fagyás-bizonyíték: képernyőkép, IOAPIC/PCI/CPU/APIC, vendég-verem, OS-info, VBox.log vége, (elég hely esetén) memóriakép
function Save-FagyasBizonyitek([string]$v, [string]$b) {
    $e0 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & $VB controlvm $v screenshotpng "$b.png" *> $null
    foreach ($i in 'ioapic', 'pci', 'cpumguest', 'apic') { & $VB debugvm $v info $i *> "$b`_$i.txt" }
    & $VB debugvm $v stack *> "$b`_stack.txt"; & $VB debugvm $v osinfo *> "$b`_osinfo.txt"
    $c = (& $VB showvminfo $v --machinereadable 2>&1 | Select-String '^CfgFile="(.+)"').Matches
    $lf = if ($c) { Join-Path (Split-Path ($c[0].Groups[1].Value -replace '\\\\', '\')) 'Logs\VBox.log' }
    if ($lf -and (Test-Path $lf)) { Get-Content $lf -Tail 300 | Set-Content "$b`_VBox_vege.log" -Encoding UTF8 }
    if ((Get-PSDrive (Split-Path $b -Qualifier).TrimEnd(':')).Free -gt 20GB) { & $VB debugvm $v dumpvmcore --filename "$b.core" *> $null }
    $ErrorActionPreference = $e0
}
function Test-ClPillanatkep {
    $e0 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $r = [bool]((& $VB snapshot $CL list --machinereadable 2>&1 | ForEach-Object { "$_" }) -match '^SnapshotName[-\d]*="join-elott"')
    $ErrorActionPreference = $e0; $r
}
# Kliens (CL01) valódi fagyása (életjel/óra 5 perce áll ÉS a pause/resume nem segített; mért: K16 #3, 32 bites vendég, e1000
# IRQ 16/17 rirr=1, IF=0-val pörög): bizonyíték, poweroff, visszaállás a 07 előtti 'join-elott' pillanatképre, a DC01-en
# maradt CL01-gépfiók törlése, majd CLVISSZA: az Invoke-Lepes a 11. lépéstől újrafuttat (lépésenként legfeljebb 2×).
# A DC01-re sem reset, sem visszaállítás SOHA.
function Restore-Cl([string]$Ok) {
    $b = Join-Path $NaploMappa "FAGYAS_$CL`_$(Get-Date -Format HHmmss)"
    Save-FagyasBizonyitek $CL $b
    if (-not (Test-ClPillanatkep)) { throw "BEFAGYAS: $CL – $Ok; nincs 'join-elott' pillanatkép, nem állítható vissza (bizonyíték: $b`_*)" }
    if ($script:ResetLepes -ge 2) { throw "BEFAGYAS: $CL – lépésenként 2 visszaállítás után is fagy ($Ok; bizonyíték: $b`_*)" }
    $script:ResetLepes++; $script:ResetDb++
    Invoke-VBox controlvm $CL poweroff | Out-Null
    Wait-Ig { -not (Test-Fut $CL) } 60 "$CL kikapcsolás" 3
    Invoke-VBox snapshot $CL restore join-elott | Out-Null
    $script:Kiesve.Remove($CL); $script:NaploKezd.Remove($CL)   # indításkor új VBox.log
    $g = Invoke-Win $DC "Get-ADComputer -Filter `"Name -eq 'CL01'`" | Remove-ADObject -Recursive -Confirm:`$false; 'gépfiók rendezve'" $CredDC 120
    Write-Naplo "FELOLDÁS (pillanatkép) $CL $($script:ResetLepes)/2 – $Ok; CL01-gépfiók a DC01-en: Rc=$($g.Rc) (bizonyíték: $b`_*)"
    throw "CLVISSZA: $CL visszaállítva a 'join-elott' pillanatképre ($Ok)"
}
function Get-Halted([string]$v) {
    $e0 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $t = (& $VB debugvm $v statistics --pattern '/TM/CPU/00/cNsHalted' 2>&1) -join ''; $ErrorActionPreference = $e0
    if ($t -match 'val="(\d+)"') { [long]$Matches[1] } else { -1 }
}
$script:NemMerheto = @{}
function Get-VboxLogMeret([string]$v) {
    $c = (& $VB showvminfo $v --machinereadable 2>$null | Select-String '^CfgFile="(.+)"').Matches
    if ($c) { $f = Join-Path (Split-Path ($c[0].Groups[1].Value -replace '\\\\', '\')) 'Logs\VBox.log'; if (Test-Path $f) { return (Get-Item $f).Length } }
    -1
}
# "Halad" (dolgozik vagy leállt), ha 3x10 s mintából bármelyikben nőtt a vCPU pihenőideje, vagy közben írt a VBox.log
# (terhelt vendégnél a pihenőidő 10 s-ig is állhat: K16 12/c, 2026-12-14). Csak a végig álló, néma gép "áll".
function Test-Halad([string]$v) {
    if (-not (Test-Fut $v)) { return $true }
    $l0 = Get-VboxLogMeret $v; $a = Get-Halted $v
    for ($i = 1; $i -le 3; $i++) {
        Start-Sleep -Seconds 10
        if (-not (Test-Fut $v)) { return $true }
        $b = Get-Halted $v
        if ($a -lt 0 -or $b -lt 0) {
            if (-not $script:NemMerheto[$v]) { $script:NemMerheto[$v] = $true; Write-Naplo "FIGYELMEZTETÉS: $v vCPU-pihenőidő nem mérhető (debugvm hiba) – elakadás-feloldás nélkül várunk" }
            return $true }
        if ($b -gt $a) { return $true }
    }
    (Get-VboxLogMeret $v) -ne $l0
}
function Resolve-Elakadas([string]$v, [string]$Mikor) {
    $b = Join-Path $NaploMappa "ELAKADAS_$v`_$(Get-Date -Format HHmmss)"
    $e0 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        # a statisztikához csak a valóban álló gép számít (feloldás előtt a vCPU 10 s alatt nem pihent)
        $allt = -not (Test-Halad $v); $mi = if ($allt) { 'ÁLLT' } else { 'nem állt' }
        if ($allt) { $script:FeloldDb++ }
        & $VB debugvm $v info ioapic *> "$b`_ioapic.txt"; & $VB debugvm $v info pci *> "$b`_pci.txt"; & $VB controlvm $v screenshotpng "$b.png" *> $null
        for ($i = 1; $i -le 3; $i++) {
            & $VB controlvm $v pause *> $null; Start-Sleep -Seconds 2; & $VB controlvm $v resume *> $null
            $ok = Test-Halad $v   # 30 s figyelés
            Write-Naplo "FELOLDÁS $v ($Mikor, előtte: $mi): $i. próba – $(if ($ok) { 'halad' } else { 'nem halad' }) (bizonyíték: $b`_*)"
            if ($ok) { if ($allt) { $script:FeloldOk++ }; return $true }
        }
    } finally { $ErrorActionPreference = $e0 }
    $false
}
function Test-Befagyas {
    # tartós lapozás: két egymást követő mérésnél (kb. 2 perc) 5000 lap/s felett -> FIGYELMEZTETÉS a naplóba
    $lp = [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).PagesPersec
    if ($lp -gt 5000) { $script:Lapoz++; if ($script:Lapoz -eq 2) { Write-Naplo "FIGYELMEZTETÉS: tartós lapozás ($lp lap/s, szabad RAM: $(Get-SzabadMb) MB) – a gazdagép kevés RAM-mal fut, a VM-ek lelassulhatnak" } }
    else { $script:Lapoz = 0 }
    foreach ($v in @($DC, $CL, $LX, $LC)) {
        # előbb a futás (list runningvms, stderr nélkül): a még nem létező VM-re (pl. LNXCL01 a klón előtt) a showvminfo
        # stderr-t ad, ami $ErrorActionPreference=Stop mellett kivételt dobott és hamis próba-hibát okozott
        if (-not (Test-Fut $v)) { $script:Kiesve.Remove($v); continue }
        $cfg = (& $VB showvminfo $v --machinereadable | Select-String '^CfgFile="(.+)"').Matches
        $f = if ($cfg) { Join-Path (Split-Path ($cfg[0].Groups[1].Value -replace '\\\\', '\')) 'Logs\VBox.log' }
        if (-not $f -or -not (Test-Path $f)) {
            if (-not $script:NemMerheto["log$v"]) { $script:NemMerheto["log$v"] = $true; Write-Naplo "FIGYELMEZTETÉS: $v VBox.log nem olvasható ($f) – a befagyás-figyelés erre a gépre nem működik" }
            $script:Kiesve.Remove($v); continue }
        if (-not $script:NaploKezd.ContainsKey($v)) { $script:NaploKezd[$v] = if (Test-Path $f) { @(Get-Content $f).Count } else { 0 } }
        # Megállt vendég (a VM órája nem halad – Hyper-V NEM módban mért): ilyenkor a VBox.log csak a vendég folytatásakor
        # ír, utólag: "TM: Giving up catch-up attempt at a N ns lag" (a GA-szívverés hosszú kiesése újraindításkor is normális, ezért az nem számít).
        # A futás eleje óta bármelyik ilyen, 300 s-nál hosszabb kiesés BEFAGYAS – akkor is, ha a vendég azóta magához tért.
        $kesve = Select-String -Path $f -Pattern 'Giving up catch-up attempt at a ([\d ]+) ns lag' -ErrorAction SilentlyContinue |
            Where-Object { $_.LineNumber -gt [int]$script:NaploKezd[$v] } | Where-Object { [long](($_.Matches[0].Groups[1].Value -replace ' ', '')) / 1e9 -ge 300 } | Select-Object -First 1
        if ($kesve -and (Resolve-Elakadas $v 'BEFAGYAS: TM catch-up')) {
            Write-Naplo "FIGYELMEZTETÉS: $v legalább 5 percig nem futott (VBox.log $($kesve.LineNumber). sor), feloldás után halad – a lépés folytatódik"
            $script:NaploKezd[$v] = @(Get-Content $f).Count; $kesve = $null }
        if ($kesve -and $v -eq $CL) { Restore-Cl "BEFAGYAS: TM catch-up, VBox.log $($kesve.LineNumber). sor" }
        if ($kesve) {
            $kep = Join-Path $NaploMappa "BEFAGYAS_$v`_$(Get-Date -Format HHmmss).png"; Invoke-VBox controlvm $v screenshotpng $kep | Out-Null
            Save-FagyasBizonyitek $v (Join-Path $NaploMappa "FAGYAS_$v`_$(Get-Date -Format HHmmss)")
            throw "BEFAGYAS: $v – a vendég legalább 5 percig nem futott (VBox.log $($kesve.LineNumber). sor: $($kesve.Line.Trim())); képernyőkép: $kep" }
        $u = if (Test-Path $f) { Select-String -Path $f -Pattern 'Guest seems to be unresponsive|Guest is alive' | Select-Object -Last 1 }
        if ($u -and $u.Line -match 'unresponsive') {
            if (-not $script:Kiesve.ContainsKey($v)) { $script:Kiesve[$v] = Get-Date }
            elseif (((Get-Date) - $script:Kiesve[$v]).TotalSeconds -ge 300 -and (Resolve-Elakadas $v 'BEFAGYAS: életjel 5 perce kiesett')) {
                Write-Naplo "FIGYELMEZTETÉS: $v életjele 5 percig kiesett, feloldás után halad – a lépés folytatódik"; $script:Kiesve[$v] = Get-Date }
            elseif (((Get-Date) - $script:Kiesve[$v]).TotalSeconds -ge 300 -and $v -eq $CL) { Restore-Cl 'BEFAGYAS: életjel 5 perce kiesett, pause/resume nem segített' }
            elseif (((Get-Date) - $script:Kiesve[$v]).TotalSeconds -ge 300) {
                $kep = Join-Path $NaploMappa "BEFAGYAS_$v`_$(Get-Date -Format HHmmss).png"
                Invoke-VBox controlvm $v screenshotpng $kep | Out-Null
                # a vCPU-k állapota kétszer, néhány mp különbséggel (pörög-e / áll-e a vendég): a képernyőkép mellé
                $cpu = Join-Path $NaploMappa "BEFAGYAS_$v`_$(Get-Date -Format HHmmss)_cpumguest.txt"
                foreach ($i in 1, 2) { "=== $(Get-Date -Format HH:mm:ss)" | Add-Content $cpu; & $VB debugvm $v info cpumguest 2>&1 | Add-Content $cpu; Start-Sleep -Seconds 5 }
                Save-FagyasBizonyitek $v (Join-Path $NaploMappa "FAGYAS_$v`_$(Get-Date -Format HHmmss)")
                throw "BEFAGYAS: $v – a vendég életjele 5 perce kiesett (VBox.log: $($u.Line.Trim())); képernyőkép: $kep"
            }
        } else { $script:Kiesve.Remove($v) }
    }
}
# a figyelt gép paramétere NEM lehet $Vm/$Cred: a feltétel-szkriptblokk a hívó $Vm-jét használja (dinamikus hatókör; K16 #2, Stop-Lx)
function Wait-Ig([scriptblock]$Felt, [int]$Mp, [string]$Mi, [int]$Koz = 10, [string]$FigyVm = '', [object[]]$FigyCred = $null) {
    $k = Get-Date; $h = $k.AddSeconds($Mp); $utolso = $k; $felold = $k.AddSeconds([Math]::Min($Mp / 2, 300))
    while ((Get-Date) -lt $h) {
        if (& $Felt) { return }
        if (((Get-Date) - $utolso).TotalSeconds -ge 60) { Test-Befagyas; Write-Naplo "   ... várakozás: $Mi ($([int]((Get-Date) - $k).TotalSeconds) / $Mp s)"; $utolso = Get-Date }
        # Windows-vendég leállás/újraindulás közben: ha az időkorlát felénél (legfeljebb 5 perc) nem válaszol és a vCPU nem pihen
        # -> feloldás; legfeljebb 5 percenként egyszer. Sikertelen feloldásnál marad a meglévő időtúllépés-ág.
        if ($FigyVm -and (Get-Date) -ge $felold -and (Test-Fut $FigyVm) -and -not (Test-WinElerheto $FigyVm $FigyCred) -and -not (Test-Halad $FigyVm)) {
            [void](Resolve-Elakadas $FigyVm $Mi); $felold = (Get-Date).AddSeconds(300) }
        Start-Sleep -Seconds $Koz
    }
    throw "időtúllépés ($Mp s): $Mi"
}
function Get-UtolsoSor([string]$Szoveg, [string]$Minta) {
    $s = @($Szoveg -split "`n" | Where-Object { $_ -match $Minta }) | Select-Object -Last 1
    if ($s) { $s.Trim() } else { '' }
}

# ---------------- Windows vendég: guestcontrol, a kimenet végén NT_RC=<kód> ----------------
$CredDC = @(@('Rendszergazda', 'nordtech', $WinJelszo), @('Rendszergazda', '', $WinJelszo))
$CredCL = @(@('Rendszergazda', 'nordtech', $WinJelszo), @($ClHelyiFelh, '', $ClHelyiJelszo))
# Windows vendég: PowerShell-kód futtatása guestcontrol-lal.
# A gazdagépi VBoxManage 7.1.6 a 'guestcontrol run' végén gyakran összeomlik (ntdll 0xC0000374 / 0xC0000005; VirtualBox
# bug #22175, javítva a 7.1.10-ben), ilyenkor a kimenet és a kilépési kód elvész, miközben a vendégen a parancs lefutott.
# Ezért: a vendégszkript egyedi (GUID-os) jelölőfájlba ír KEZDET, majd a kimenet + VEGE NT_RC=<kód> sort (UTF-8, így az
# ékezetek is helyesek – a vendég konzol-kimenete 852-es kódlapú); a run kilépési kódját csak naplózzuk; a jelölőfájlt
# copyfrom-mal olvassuk (csak olvasás: 3× ismételhető). KEZDET van, VEGE nincs → várunk és újraolvasunk; a run-t nem
# futtatjuk újra vakon (újrapróbálás csak akkor, ha KEZDET sincs: a parancs el sem indult). Visszaad: Rc, Ki.
function Read-WinJelolo([string]$Vm, [string[]]$A, [string]$Vki, [string]$Id) {
    $hf = Join-Path $Tmp (Split-Path $Vki -Leaf)
    for ($p = 1; $p -le 3; $p++) {
        Remove-Item $hf -ErrorAction SilentlyContinue
        [void](Invoke-VBoxIdo 120 (@('guestcontrol', $Vm, 'copyfrom') + $A + @('--target-directory', "$Tmp\", $Vki)))
        if ((Test-Path $hf) -and (Get-Item $hf).Length -gt 0) {
            $t = [IO.File]::ReadAllText($hf, [Text.Encoding]::UTF8); Remove-Item $hf -ErrorAction SilentlyContinue
            if ($t -match "KEZDET $Id") { return $t }
        }
        Start-Sleep -Seconds (2 + $p)
    }
    return $null
}
function Invoke-Win([string]$Vm, [string]$Kod, [object[]]$Cred, [int]$Mp = 600) {
    $id = [guid]::NewGuid().ToString('N'); $f = Join-Path $Tmp "w_$id.ps1"; $vki = "C:\Windows\Temp\w_$id.out"
    $teljes = "`$ErrorActionPreference='Stop'; `$ProgressPreference='SilentlyContinue'`r`n" +
        "`$NT_u = New-Object Text.UTF8Encoding `$false; [IO.File]::WriteAllText('$vki', `"KEZDET $id`r`n`", `$NT_u)`r`n" +
        "`$NT_l = New-Object System.Collections.Generic.List[string]; `$NT_rc = 0`r`n" +
        "try { & {`r`n$Kod`r`n} | Out-String -Stream | ForEach-Object { `$NT_l.Add(`$_); `$_ } } catch { `$NT_l.Add('HIBA: ' + `$_); 'HIBA: ' + `$_; `$NT_rc = 1 }`r`n" +
        "`$NT_l.Add(`"NT_RC=`$NT_rc`"); `$NT_l.Add(`"VEGE $id`"); [IO.File]::AppendAllText('$vki', ((`$NT_l -join `"`r`n`") + `"`r`n`"), `$NT_u); `"NT_RC=`$NT_rc`""
    [IO.File]::WriteAllText($f, $teljes, (New-Object Text.UTF8Encoding $true))
    $utolso = ''
    try {
        foreach ($c in $Cred) {
            $d = @(); if ($c[1]) { $d = @('--domain', $c[1]) }
            $a = @('--username', $c[0], '--password', $c[2]) + $d
            $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
            $k1 = Invoke-VBoxIdo 120 (@('guestcontrol', $Vm, 'copyto') + $a + @('--target-directory', 'C:\Windows\Temp\', $f))
            $ok = ($LASTEXITCODE -eq 0); $t = $null
            if ($ok) {
                $ki = Invoke-VBoxIdo ($Mp + 120) (@('guestcontrol', $Vm, 'run') + $a + @('--timeout', "$($Mp * 1000)", '--wait-stdout', '--wait-stderr',
                    '--exe', 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe', '--', 'powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass',
                    '-File', ("C:\Windows\Temp\" + (Split-Path $f -Leaf)))) $(if ($Mp -gt 60) { $Vm } else { '' })
                $gk = $LASTEXITCODE
                $t = Read-WinJelolo $Vm $a $vki $id
                $h = (Get-Date).AddSeconds($Mp)
                $ut = Get-Date
                while ($t -and $t -notmatch "VEGE $id" -and (Get-Date) -lt $h) { Start-Sleep -Seconds 5; $t = Read-WinJelolo $Vm $a $vki $id   # fut még a vendégen
                    if (((Get-Date) - $ut).TotalSeconds -ge 60) { Write-Naplo "   ... folyamatban: $($script:AktLepes) – $Vm (a vendégen fut, VEGE még nincs)"; $ut = Get-Date; Test-Befagyas } }
                if ($t -match "VEGE $id") { [void](Invoke-VBoxIdo 120 (@('guestcontrol', $Vm, 'rm') + $a + @($vki, ("C:\Windows\Temp\" + (Split-Path $f -Leaf))))) }
                if ($gk -ne 0) { Write-Naplo "$Vm : a VBoxManage guestcontrol run kilépési kódja $gk (csak naplózva; az eredmény a jelölőfájlból)" }
            }
            $ErrorActionPreference = $e
            if ($ok) {
                if ($t -match "VEGE $id" -and $t -match 'NT_RC=(\d+)') {
                    $rc = [int]$Matches[1]; $tiszta = ($t -split "`r?`n" | Where-Object { $_ -notmatch "^(KEZDET|VEGE) $id$" }) -join "`r`n"
                    return [pscustomobject]@{ Rc = $rc; Ki = $tiszta } }
                if ($t) { return [pscustomobject]@{ Rc = -1; Ki = "a vendégen elindult, de $Mp s alatt nem fejeződött be (KEZDET van, VEGE nincs): $($t.Trim())" } }   # nem futtatjuk újra
                $utolso = "a parancs nem indult el (nincs jelölőfájl; guestcontrol kód: $gk): $($ki.Trim())"
            } else { $utolso = "copyto hiba: $($k1.Trim())" }
        }
    } finally { Remove-Item $f -ErrorAction SilentlyContinue }     # szándékos: az ideiglenes fájl hiánya nem hiba
    return [pscustomobject]@{ Rc = -1; Ki = $utolso }
}
# Közös hibaszöveg: üres kimenetnél is egyértelmű (gép/parancs, Rc, "(nincs kimenet)")
function Get-HibaSzoveg([string]$Mi, $R) { $k = ("$($R.Ki)".Trim() -replace '\s*\r?\n\s*', ' | '); if (-not $k) { $k = '(nincs kimenet)' }; "$Mi – Rc=$($R.Rc): $k" }
# a VM 1. (belső hálós) kártyájának MAC-címe: a 07_cl01_join ez alapján találja meg a kártyát (a neve típusváltás után más)
function Get-BelsoMac([string]$Vm) { ((& $VB showvminfo $Vm --machinereadable | Select-String '^macaddress1="(\w+)"').Matches[0].Groups[1].Value) }
function Test-WinElerheto([string]$Vm, [object[]]$Cred) { (Invoke-Win $Vm "'elérhető'" $Cred 60).Rc -eq 0 }

# ---------------- Linux vendég: SSH a NAT-porttovábbításon át (kulcs: $Kulcs) ----------------
$SshAlap = @('-i', $Kulcs, '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no', '-o', "UserKnownHostsFile=$(Join-Path (Split-Path $Kulcs) 'known_hosts')",
             '-o', 'ConnectTimeout=10', '-o', 'ServerAliveInterval=30', '-o', 'ServerAliveCountMax=4', '-o', 'LogLevel=ERROR')
# Linux parancs SSH-n; a vendégen 'timeout' határolja a futást (alap 30 perc), hogy egy beragadt parancs ne tartsa fel az indítót
function Invoke-Lx([int]$Port, [string]$Parancs, [AllowNull()][object]$Bemenet = $null, [int]$Mp = 1800) {
    # A csövön átadott bemenet (jelszó) elejére UTF-8 kódlapú konzolból BOM kerül, a végére \r (mérve: EF BB BF ... \r \n),
    # amitől a 'sudo -S' rossz jelszót lát. A vendégen levágjuk, így a gazdagép konzol-beállításától függetlenül működik.
    if ($null -ne $Bemenet) { $Parancs = "sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r`$//' | { $Parancs; }" }
    $Parancs = "timeout $Mp bash -c " + "'" + ($Parancs -replace "'", "'\''") + "'"
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    if ($null -ne $Bemenet) { $ki = $Bemenet | & ssh @SshAlap -p $Port "$LinuxFelh@127.0.0.1" $Parancs 2>&1 | ForEach-Object { "$_" } | Out-String }
    else { $ki = & ssh @SshAlap -p $Port "$LinuxFelh@127.0.0.1" $Parancs 2>&1 | ForEach-Object { "$_" } | Out-String }
    $kod = $LASTEXITCODE; $ErrorActionPreference = $e
    return [pscustomobject]@{ Rc = $kod; Ki = $ki }
}
function Test-LxElerheto([int]$Port) { (Invoke-Lx $Port 'true').Rc -eq 0 }
function Copy-Lx([int]$Port, [string[]]$Forras, [string]$CelUt) {
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $ki = & scp @SshAlap -P $Port -r @Forras "$LinuxFelh@127.0.0.1:$CelUt" 2>&1 | ForEach-Object { "$_" } | Out-String; $kod = $LASTEXITCODE
    $ErrorActionPreference = $e
    if ($kod -ne 0) { throw "scp -> $CelUt hiba ($kod): $ki" }
}

# ---------------- Billentyűzet (magyar kiosztás) a konzolra gépeléshez ----------------
$Bill = @{}
$betuk = @{a=0x1E;b=0x30;c=0x2E;d=0x20;e=0x12;f=0x21;g=0x22;h=0x23;i=0x17;j=0x24;k=0x25;l=0x26;m=0x32;n=0x31;o=0x18;p=0x19;q=0x10;r=0x13;s=0x1F;t=0x14;u=0x16;v=0x2F;w=0x11;x=0x2D;y=0x2C;z=0x15}
foreach ($k in $betuk.Keys) { $Bill[[string]$k] = @('', $betuk[$k]) }
# a számjegyeknél zárójel kell: a vessző erősebben köt, mint a + (enélkül az '1' az Esc scancode-ját kapta)
for ($i = 1; $i -le 9; $i++) { $Bill["$i"] = @('', (1 + $i)) }; $Bill['0'] = @('', 0x29)
@{"'"=2;'"'=3;'+'=4;'!'=5;'%'=6;'/'=7;'='=8;'('=9;')'=0x0A}.GetEnumerator() | ForEach-Object { $Bill[$_.Key] = @('S', $_.Value) }
$Bill[' '] = @('', 0x39); $Bill['.'] = @('', 0x34); $Bill[','] = @('', 0x33); $Bill['-'] = @('', 0x35)
$Bill[':'] = @('S', 0x34); $Bill['?'] = @('S', 0x33); $Bill['_'] = @('S', 0x35)
@{'\'=0x10;'|'=0x11;'['=0x21;']'=0x22;'{'=0x30;'}'=0x31;'@'=0x2F;'#'=0x2D;'&'=0x2E;';'=0x33;'*'=0x35;'$'=0x27}.GetEnumerator() |
    ForEach-Object { $Bill[$_.Key] = @('A', $_.Value) }
function Send-Kod([string]$Vm, [string[]]$k) {
    for ($i = 0; $i -lt $k.Count; $i += 40) { Invoke-VBox controlvm $Vm keyboardputscancode @($k[$i..([Math]::Min($i + 39, $k.Count - 1))]) | Out-Null; Start-Sleep -Milliseconds 60 }
}
# $script:CapsBe: ha a vendégben be van kapcsolva a Caps Lock, a kis- és nagybetűket felcserélve kell küldeni
$script:CapsBe = $false
function Send-Szoveg([string]$Vm, [string]$Szoveg, [switch]$Enter, [switch]$Egyben) {
    if ($script:CapsBe) { $Szoveg = -join ($Szoveg.ToCharArray() | ForEach-Object { if ([char]::IsUpper($_)) { [char]::ToLower($_) } else { [char]::ToUpper($_) } }) }
    # a nagybetűket Caps Lockkal gépeljük (a Shift+betű a keyboardputscancode-dal megbízhatatlan)
    foreach ($r in ([regex]::Split($Szoveg, '([A-Z]+)') | Where-Object { $_ -ne '' })) {
        $caps = $r -cmatch '^[A-Z]+$'; if ($caps) { Send-Kod $Vm @('3a', 'ba'); Start-Sleep -Milliseconds 300 }
        $k = @()
        foreach ($ch in $r.ToLower().ToCharArray()) {
            $e = $Bill[[string]$ch]; if (-not $e) { throw "nincs billentyű-leképezés: '$ch'" }
            $m = '{0:x2}' -f $e[1]; $b = '{0:x2}' -f ($e[1] -bor 0x80)
            switch ($e[0]) { 'S' { $k += '2a', $m, $b, 'aa' } 'A' { $k += 'e0', '38', $m, $b, 'e0', 'b8' } default { $k += $m, $b } }
        }
        # -Egyben: egy hívásban (jelszómező – a betűnkénti küldésnél a Windows bejelentkező felülete karaktert vesztett);
        # egyébként betűnként, szünettel (hosszú parancsoknál a gyors gépelésből karakterek vesznek el)
        if ($Egyben) { Send-Kod $Vm $k }
        else { for ($i = 0; $i -lt $k.Count; ) {
            $n = if ($k[$i] -eq '2a') { 4 } elseif ($k[$i] -eq 'e0') { 6 } else { 2 }
            Send-Kod $Vm $k[$i..($i + $n - 1)]; $i += $n; Start-Sleep -Milliseconds 80
        } }
        if ($caps) { Start-Sleep -Milliseconds 300; Send-Kod $Vm @('3a', 'ba'); Start-Sleep -Milliseconds 300 }
    }
    if ($Enter) { Send-Kod $Vm @('1c', '9c') }
}
# Önellenőrzés: a gépeléshez használt minden karakterre van scancode, és a számjegyek / jelek a várt kódot adják
# (egy korábbi precedencia-hiba miatt az '1' az Esc kódját kapta, és csendben elrontotta a jelszót)
$Vart = @{ '0' = 0x29; '1' = 0x02; '5' = 0x06; '9' = 0x0A; '!' = 0x05; '/' = 0x07; ':' = 0x34; '-' = 0x35; 'z' = 0x15; 'y' = 0x2C }
foreach ($kv in $Vart.GetEnumerator()) {
    $e = $Bill[$kv.Key]
    if (-not $e -or $e.Count -ne 2 -or [int]$e[1] -ne $kv.Value) { Write-Host "HIBA: billentyűtábla: '$($kv.Key)' -> $($e -join ',') (várt: $($kv.Value))"; exit 1 }
}
foreach ($Sz in @($WinJelszo, $LinuxJelszo, $LinuxFelh, 'cmd /c for %x in (d e f g h i j) do if exist %x:\nts.cmd %x:\nts.cmd', 'sudo mount -o ro /dev/sr0 /mnt/ntboot')) {
    foreach ($ch in $Sz.ToLower().ToCharArray()) { if (-not $Bill[[string]$ch]) { Write-Host "HIBA: billentyűtábla: nincs scancode a(z) '$ch' karakterhez"; exit 1 } }
}

# Optikai meghajtó: a VM $Sorszam. DVD-helyére (0-tól) csatolja az ISO-t; ha nincs DVD-hely, hibát ad
# (a DVD-meghajtókat a 00_vm_import.ps1 hozza létre kikapcsolt gépen, futó gépre nem csatolható új)
function Mount-Iso([string]$Vm, [string]$Iso, [int]$Sorszam = 0) {
    $helyek = @(& $VB showvminfo $Vm --machinereadable | Select-String '^"(.+)-(\d+)-(\d+)"="(emptydrive|.+\.iso)"')
    if ($helyek.Count -le $Sorszam) { throw "$Vm : nincs $($Sorszam + 1). DVD-meghajtó (futtasd újra kikapcsolt géppel a 00_vm_import.ps1-et)" }
    $g = $helyek[$Sorszam].Matches[0].Groups
    Invoke-VBox storageattach $Vm --storagectl $g[1].Value --port $g[2].Value --device $g[3].Value --type dvddrive --medium $Iso --forceunmount | Out-Null
    Write-Naplo "$Vm : ISO csatolva ($($g[1].Value) $($g[2].Value)/$($g[3].Value)): $Iso"
}
function New-Iso([string]$Mappa, [string]$Ki) {
    Add-Type -TypeDefinition @"
using System; using System.IO; using System.Runtime.InteropServices; using System.Runtime.InteropServices.ComTypes;
public static class NtIso { public static void Ir(object s, string p) { IStream st = (IStream)s; byte[] b = new byte[65536]; IntPtr r = Marshal.AllocHGlobal(4);
  using (FileStream f = File.Create(p)) { while (true) { st.Read(b, b.Length, r); int n = Marshal.ReadInt32(r); if (n <= 0) break; f.Write(b, 0, n); } } Marshal.FreeHGlobal(r); } }
"@ -ErrorAction SilentlyContinue      # szándékos: a típus egy futáson belül már betöltve lehet
    $fsi = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $fsi.FileSystemsToCreate = 3; $fsi.VolumeName = 'NTBOOT'; $fsi.WorkingDirectory = $Tmp; $fsi.Root.AddTree($Mappa, $false)
    [NtIso]::Ir($fsi.CreateResultImage().ImageStream, $Ki)
}

# Windows-vendég Guest Additions igazítása a gazdagép VirtualBox-verziójához (VirtualBox-frissítés után meglévő gépnél,
# és a CL01-nél: az OVA-ban gyárilag 7.2.6 van, a 7.1.16-os gazdán nem támogatott párosítás). A GA-telepítő a guestcontrolt
# adó VBoxService-t is lecseréli (a futó munkamenet megszakad), ezért SYSTEM ütemezett feladatként fut leválasztva:
# (újabb vendég-GA esetén előbb eltávolítás) -> telepítés az architektúrának megfelelő telepítővel (x86 / amd64) -> napló
# C:\nt_ga_install.log -> újraindítás; a gazda a verzió és a guestcontrol visszatérését várja, különben hangos HIBA.
function Sync-WinGa([string]$Vm, [object[]]$Cred) {
    $gv = ((& $VB guestproperty get $Vm /VirtualBox/GuestAdd/Version) -join '' -replace '.*Value:\s*', '').Trim()
    $hv = ((& $VB --version) -replace 'r\d+.*$', '').Trim()
    if ($gv -eq $hv) { return "GA rendben ($gv)" }
    Write-Naplo "$Vm : a vendég GA $gv, a VirtualBox $hv – GA igazítása"
    Mount-Iso $Vm (Join-Path (Split-Path $VB) 'VBoxGuestAdditions.iso') 0
    $kod = @'
$hv = '__HV__'
$d = (Get-PSDrive -PSProvider FileSystem | Where-Object { Test-Path (Join-Path $_.Root 'VBoxWindowsAdditions.exe') } | Select-Object -First 1).Root
if (-not $d) { throw 'a GA-lemez nem látszik a vendégen' }
$exe = Join-Path $d $(if ([Environment]::Is64BitOperatingSystem) { 'VBoxWindowsAdditions-amd64.exe' } else { 'VBoxWindowsAdditions-x86.exe' })
& (Join-Path $d 'cert\VBoxCertUtil.exe') add-trusted-publisher (Join-Path $d 'cert\vbox*.cer') --root (Join-Path $d 'cert\vbox*.cer') 2>&1 | Out-Null
$gm = "$env:ProgramFiles\Oracle\VirtualBox Guest Additions"; $el = ''
$van = (Get-ItemProperty 'HKLM:\SOFTWARE\Oracle\VirtualBox Guest Additions' -ErrorAction SilentlyContinue).Version
if ($van -and [version]($van -replace '[^\d.].*$', '') -gt [version]$hv -and (Test-Path "$gm\uninst.exe")) { $el = "`"$gm\uninst.exe`" /S _?=$gm >> C:\nt_ga_install.log 2>&1 & echo eltavolitas %ERRORLEVEL% >> C:\nt_ga_install.log & " }
$a = New-ScheduledTaskAction -Execute cmd.exe -Argument "/c echo GA $van -^> $hv > C:\nt_ga_install.log & $el`"$exe`" /S >> C:\nt_ga_install.log 2>&1 & echo GA exit %ERRORLEVEL% >> C:\nt_ga_install.log & shutdown /r /t 10 /f /d p:0:0"
Register-ScheduledTask -TaskName NT-GA-Frissites -Action $a -User SYSTEM -RunLevel Highest -Force | Out-Null; Start-ScheduledTask -TaskName NT-GA-Frissites
"elindult ($(Split-Path $exe -Leaf)$(if ($el) { ', előtte eltávolítás' }))"
'@
    $r = Invoke-Win $Vm ($kod.Replace('__HV__', $hv)) $Cred 120
    if ($r.Rc -ne 0) { throw (Get-HibaSzoveg "$Vm GA-igazítás indítása" $r) }
    Write-Naplo "$Vm : $(($r.Ki -replace '\s*NT_RC=\d+', '').Trim())"
    Start-Sleep -Seconds 90
    Wait-Ig { ((& $VB guestproperty get $Vm /VirtualBox/GuestAdd/Version) -join '') -match "Value:\s*$([regex]::Escape($hv))$" -and (Test-WinElerheto $Vm $Cred) } 1500 "$Vm GA $hv + guestcontrol (GA-igazítás után)" 20 $Vm $Cred
    $t = Invoke-Win $Vm "Unregister-ScheduledTask NT-GA-Frissites -Confirm:`$false; Get-Content C:\nt_ga_install.log | Select-Object -Last 2" $Cred 60
    "GA igazítva: $gv -> $hv ($((($t.Ki -replace '\s*NT_RC=\d+', '').Trim()) -replace '\s*\r?\n\s*', '; '))"
}

# ---------------- Vendég-előkészítés (csak ha a vezérlés még nem működik) ----------------
function Initialize-Dc {
    # Ha a Guest Additions már egyszer jelentkezett (VM-tulajdonság), csak a vendég elindulását várjuk
    $ga = (& $VB guestproperty get $DC /VirtualBox/GuestAdd/Version) -join ''
    $gaIso = Join-Path (Split-Path $VB) 'VBoxGuestAdditions.iso'   # a VirtualBox telepítési mappájából (nem feltétlenül C:\Program Files)
    # kikapcsolás (poweroff) után a tulajdonság törlődik, és a frissen indult vendég csak ~10 s múlva jelenti újra (K17 19:46:
    # emiatt a konzolos újratelepítés indult volna); a VM korábbi VBox.log-jai viszont megőrzik a GA-jelentést
    if ($ga -notmatch 'Value:') {
        $cfg = (& $VB showvminfo $DC --machinereadable | Select-String '^CfgFile="(.+)"').Matches
        $lg = if ($cfg) { Join-Path (Split-Path ($cfg[0].Groups[1].Value -replace '\\\\', '\')) 'Logs' }
        if ($lg -and (Test-Path $lg) -and (Select-String -Path (Join-Path $lg 'VBox.log*') -Pattern 'Guest Additions information report' -SimpleMatch -List -ErrorAction SilentlyContinue)) {
            Write-Naplo "$DC : a Guest Additions korábban már jelentkezett (VBox.log) – csak az indulást várjuk"; $ga = 'Value: (VBox.log)' }
    }
    if ($ga -match 'Value:') {
        Wait-Ig { Test-WinElerheto $DC $CredDC } 900 "$DC guestcontrol (indulás)" 20 $DC $CredDC
        return (Sync-WinGa $DC $CredDC)
    }
    Write-Naplo "$DC : nincs Guest Additions – telepítés a konzolon át"
    # 1. DVD: a VirtualBox GA-ISO; 2. DVD: saját kis ISO az nts.cmd-vel (megkeresi a GA-ISO-t és csendben telepít)
    $m = Join-Path $Tmp 'win_boot'; New-Item -ItemType Directory -Force $m | Out-Null
    $cmd = @'
@echo off
rem NordTech vendég-előkészítés: VirtualBox Guest Additions csendes telepítése, majd újraindítás
set G=
for %%d in (d e f g h i j) do if exist %%d:\cert\VBoxCertUtil.exe set G=%%d:
if "%G%"=="" (echo GA-ISO nem talalhato > c:\nt_ga_install.log & exit /b 1)
"%G%\cert\VBoxCertUtil.exe" add-trusted-publisher "%G%\cert\vbox*.cer" --root "%G%\cert\vbox*.cer" > c:\nt_ga_install.log 2>&1
"%G%\VBoxWindowsAdditions.exe" /S >> c:\nt_ga_install.log 2>&1
echo GA exit %ERRORLEVEL% >> c:\nt_ga_install.log
shutdown /r /t 15
'@
    [IO.File]::WriteAllText((Join-Path $m 'nts.cmd'), ($cmd -replace "`r?`n", "`r`n"), (New-Object Text.ASCIIEncoding))
    # az ISO tartalma állandó; ha már létezik (pl. egy futó VM-be csatolva), újrahasznosítjuk
    $iso = Join-Path $Tmp 'nt_win_boot.iso'; if (-not (Test-Path $iso)) { New-Iso $m $iso }
    Mount-Iso $DC $gaIso 0
    Mount-Iso $DC $iso 1
    Write-Naplo "$DC : várakozás a bejelentkező képernyőre (240 s)"; Start-Sleep -Seconds 240
    # A vendég Caps Lock állapota nem kérdezhető le (GA nélkül), ezért a próbák felváltva a két kis/nagybetű-állással
    # gépelik a jelszót (ha a Caps Lock be van kapcsolva, a fordított írásmód adja a helyes jelszót).
    for ($proba = 1; $proba -le 4; $proba++) {
        Write-Naplo "$DC : $proba. próba – belépés (Ctrl+Alt+Del, jelszó), Futtatás ablak, nts.cmd"
        Send-Kod $DC @('01', '81'); Start-Sleep -Seconds 3                                       # Esc: esetleges hibaüzenet bezárása
        # azonos kiinduló állapot minden próbánál: Win+L (ha egy korábbi próba már belépett, zárol; a belépő képernyőn hatástalan),
        # Shift (a kikapcsolt kijelző ébresztése), Ctrl+Alt+Del -> jelszómező (belépés vagy feloldás). Mért: a 2. próba a már
        # belépett munkamenetben a Ctrl+Alt+Del menüt kapta, a jelszó + Enter zárolta a gépet, és a további gépelés elveszett.
        Send-Kod $DC @('e0', '5b', '26', 'a6', 'e0', 'db'); Start-Sleep -Seconds 5              # Win+L
        Send-Kod $DC @('2a', 'aa'); Start-Sleep -Seconds 3                                       # Shift: ébresztés
        Send-Kod $DC @('1d', '38', 'e0', '53', 'e0', 'd3', 'b8', '9d'); Start-Sleep -Seconds 8   # Ctrl+Alt+Del
        Send-Kod $DC @('1d', '1e', '9e', '9d', '0e', '8e'); Start-Sleep -Seconds 1              # Ctrl+A, Backspace: üres jelszómező
        Send-Szoveg $DC $WinJelszo -Enter -Egyben; Start-Sleep -Seconds 90                                 # belépés, Kiszolgálókezelő indul
        Send-Kod $DC @('01', '81'); Start-Sleep -Seconds 2                                       # Esc (felugró ablak)
        # a belépés utáni első másodpercekben az induló Kiszolgálókezelő elveheti a fókuszt: a második Win+R ugyanazt a
        # Futtatás ablakot hozza előre; a parancs elé szóköz kerül (a Futtatás ablak levágja), így ha az első leütés elvész,
        # az nem a parancs első betűje (mért: 'md' a 'cmd' helyett)
        Send-Kod $DC @('e0', '5b', '13', '93', 'e0', 'db'); Start-Sleep -Seconds 5              # Win+R
        Send-Kod $DC @('e0', '5b', '13', '93', 'e0', 'db'); Start-Sleep -Seconds 3              # Win+R újra
        Send-Kod $DC @('1d', '1e', '9e', '9d'); Start-Sleep -Seconds 1                          # Ctrl+A (előző szöveg törlése)
        Send-Kod $DC @('0e', '8e'); Start-Sleep -Seconds 1                                       # Backspace
        # csak kisbetű: ha a Caps Lock be van kapcsolva, minden betű egyformán nagy lesz, a parancs úgy is működik
        Send-Szoveg $DC ' cmd /c for %x in (d e f g h i j) do if exist %x:\nts.cmd %x:\nts.cmd' -Enter
        try { Wait-Ig { Test-WinElerheto $DC $CredDC } 1200 "$DC Guest Additions (telepítés + újraindítás)" 30 $DC $CredDC; return "Guest Additions telepítve ($proba. próba)" }
        catch { Invoke-VBox controlvm $DC screenshotpng (Join-Path $NaploMappa "$DC`_ga_proba$proba.png") | Out-Null; Write-Naplo "$DC : $proba. próba sikertelen: $($_.Exception.Message) (képernyőkép a naplómappában)" }
    }
    throw "$DC : a Guest Additions telepítése 4 próbából sem sikerült"
}
function Initialize-Lx([string]$Vm, [int]$Port) {
    # a sikeres előkészítés jelölőt tesz a VM-re (extradata); jelölő nélkül friss gép: a hiányzó SSH várt állapot,
    # a várakozás csak a rendszerindulásra kell (az Ubuntu OVA-ban nincs Guest Additions, amiből az indulás látszana)
    $friss = -not ((& $VB getextradata $Vm 'NordTech/SshKesz') -match 'Value: 1')
    if ($friss) { Write-Naplo "$Vm : friss gép, még nincs SSH: rendszerindulás kivárása (legfeljebb 240 s, nem hiba), utána konzolos előkészítés" }
    try { Wait-Ig { Test-LxElerheto $Port } 600 "$Vm SSH (indulás)" 15; [void](& $VB setextradata $Vm 'NordTech/SshKesz' 1); return 'SSH már működik' }
    catch { if ($friss) { Write-Naplo "$Vm : az SSH nem felel (friss gépen várt) – vendég-előkészítés következik" } else { Write-Naplo "$Vm : $($_.Exception.Message) – vendég-előkészítés következik" } }
    Write-Naplo "$Vm : SSH nem érhető el – openssh-server + kulcs telepítése a konzolon át"
    $m = Join-Path $Tmp 'linux_boot'; New-Item -ItemType Directory -Force $m | Out-Null
    Copy-Item "$Kulcs.pub" (Join-Path $m 'id.pub') -Force
    $sh = @'
#!/bin/bash
# NordTech vendég-előkészítés: openssh-server + a gazdagép SSH-kulcsa
exec > /root/nt_bootstrap.log 2>&1
set -x
U="${SUDO_USER:-$(logname)}"; D="$(dirname "$0")"
export DEBIAN_FRONTEND=noninteractive
# frissítési szabályzat: a telepítés idejére az automatikus frissítés tiltva (különben a friss gépen elindul, és a leállítást is feltartja)
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer; systemctl mask apt-daily.timer apt-daily-upgrade.timer
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 install -y openssh-server
H=$(getent passwd "$U" | cut -d: -f6)
mkdir -p "$H/.ssh"; touch "$H/.ssh/authorized_keys"
grep -qF "$(cat "$D/id.pub")" "$H/.ssh/authorized_keys" || cat "$D/id.pub" >> "$H/.ssh/authorized_keys"
chown -R "$U:$U" "$H/.ssh"; chmod 700 "$H/.ssh"; chmod 600 "$H/.ssh/authorized_keys"
systemctl enable --now ssh
echo "NT BOOTSTRAP KESZ"
'@
    [IO.File]::WriteAllText((Join-Path $m 's.sh'), ($sh -replace "`r", ''), (New-Object Text.UTF8Encoding $false))
    $iso = Join-Path $Tmp 'nt_linux_boot.iso'; if (-not (Test-Path $iso)) { New-Iso $m $iso }   # állandó tartalom, újrahasznosítható
    Mount-Iso $Vm $iso
    for ($proba = 1; $proba -le 2; $proba++) {
        Write-Naplo "$Vm : $proba. próba – belépés a tty3-on"
        Start-Sleep -Seconds 20
        Send-Kod $Vm @('1d', '38', '3d', 'bd', 'b8', '9d'); Start-Sleep -Seconds 4              # Ctrl+Alt+F3 (szöveges konzol)
        Send-Szoveg $Vm $LinuxFelh -Enter; Start-Sleep -Seconds 4
        Send-Szoveg $Vm $LinuxJelszo -Enter -Egyben; Start-Sleep -Seconds 8
        Send-Szoveg $Vm 'sudo mkdir -p /mnt/ntboot' -Enter; Start-Sleep -Seconds 3
        Send-Szoveg $Vm $LinuxJelszo -Enter -Egyben; Start-Sleep -Seconds 3                              # sudo jelszó
        Send-Szoveg $Vm 'sudo mount -o ro /dev/sr0 /mnt/ntboot' -Enter; Start-Sleep -Seconds 4
        Send-Szoveg $Vm 'sudo bash /mnt/ntboot/s.sh' -Enter
        try { Wait-Ig { Test-LxElerheto $Port } 600 "$Vm SSH (openssh-server telepítés)" 15; [void](& $VB setextradata $Vm 'NordTech/SshKesz' 1); return "SSH telepítve ($proba. próba)" }
        catch { Write-Naplo "$Vm : $($proba). próba sikertelen: $($_.Exception.Message)" }
    }
    Invoke-VBox controlvm $Vm screenshotpng (Join-Path $NaploMappa "$Vm`_ssh_elokeszites.png") | Out-Null
    throw "$Vm vendég-előkészítés sikertelen (konzol képernyőképe: $NaploMappa\$Vm`_ssh_elokeszites.png)"
}
# Friss Ubuntun a rendszerindulás után elindulhat az automatikus frissítés (unattended-upgrade); ilyenkor a poweroff
# megvárja ("Unattended-upgrade in progress during shutdown"), akár egy óráig. Ezért leállítás előtt – a frissítési
# szabályzatnak megfelelően – az időzítőket letiltjuk, a futó frissítést szabályosan leállítjuk, csak utána poweroff.
$LxLeallit = @'
systemctl disable --now apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1; systemctl mask apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1
if pgrep -f /usr/bin/unattended-upgrade >/dev/null; then
    timeout 120 systemctl stop apt-daily-upgrade.service; pkill -TERM -f /usr/bin/unattended-upgrade
    for i in $(seq 1 24); do pgrep -f /usr/bin/unattended-upgrade >/dev/null || break; sleep 5; done
    # a SIGTERM-et csak csomagok között veszi figyelembe; letöltés/előkészítés közben 2 perc után leállítjuk (a 00_mind.sh dpkg --configure -a-val rendez)
    if pgrep -f /usr/bin/unattended-upgrade >/dev/null; then pkill -KILL -f /usr/bin/unattended-upgrade; echo kenyszeritve; fi
    echo futo_automatikus_frissites_leallitva
fi
systemctl stop unattended-upgrades.service >/dev/null 2>&1   # a leállításkor várakozó segédje ne tartsa fel a poweroff-ot
systemctl poweroff
'@
function Stop-Lx([string]$Vm, [int]$Port) {
    if (-not (Test-Fut $Vm)) { return }
    # szkriptfájlként (LF) másoljuk át: a többsoros parancs a natív paraméterátadásban sérülne
    $lf = Join-Path $Tmp 'nt_leallit.sh'; [IO.File]::WriteAllText($lf, ($LxLeallit -replace "`r", '') + "`n", (New-Object Text.UTF8Encoding $false))
    Copy-Lx $Port @($lf) '/tmp/'
    $r = Invoke-Lx $Port "sudo -S -p '' bash /tmp/nt_leallit.sh" $LinuxJelszo 1200
    if ($r.Ki -match 'leallitva') { Write-Naplo "$Vm : futó automatikus frissítés leállítva a leállítás előtt$(if ($r.Ki -match 'kenyszeritve') { ' (2 perc után kényszerítve)' } else { ' (szabályosan)' })" }
    try { Wait-Ig { -not (Test-Fut $Vm) } 360 "$Vm leállás" 5; return } catch { Write-Naplo "$Vm : 300 s alatt nem állt le (poweroff kérés: Rc=$($r.Rc)) – ACPI leállítás" }
    [void](Invoke-Lx $Port "sudo -S -p '' sync" $LinuxJelszo 60)
    Invoke-VBox controlvm $Vm acpipowerbutton | Out-Null
    try { Wait-Ig { -not (Test-Fut $Vm) } 300 "$Vm leállás (ACPI)" 5; return } catch { }
    Invoke-VBox controlvm $Vm screenshotpng (Join-Path $NaploMappa "$Vm`_leallas_$(Get-Date -Format 'HHmmss').png") | Out-Null
    Write-Naplo "FIGYELMEZTETÉS: $Vm ACPI-ra sem állt le – kemény kikapcsolás (képernyőkép a naplómappában)"
    Invoke-VBox controlvm $Vm poweroff | Out-Null
    Wait-Ig { -not (Test-Fut $Vm) } 60 "$Vm kikapcsolás" 3
}

# 00_vm_import.ps1 hívása külön PowerShell-folyamatban (a benne lévő 'exit' ne állítsa le az indítót)
function Invoke-Import([switch]$KlonNelkul) {
    $parm = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot '00_vm_import.ps1'),
              '-OvaMappa', $OvaMappa, '-OvaDC01', $OvaDC01, '-OvaCL01', $OvaCL01, '-OvaLNX01', $OvaLNX01, '-Cel', $Cel, '-BelsoHalo', $BelsoHalo, '-NatHalo', $NatHalo, '-NatCim', $NatCim, '-SshPort', $SshPort)
    if ($Utotag) { $parm += '-Utotag', $Utotag }                       # üres szöveg nem adható át paraméterként
    if ($NemAllitjaGepmappat) { $parm += '-NemAllitjaGepmappat' }
    if ($KlonNelkul) { $parm += '-KlonNelkul' }
    $parm += '-Profil', $Profil
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $ki = & powershell @parm 2>&1 | ForEach-Object { "$_" } | Out-String; $kod = $LASTEXITCODE; $ErrorActionPreference = $e
    Add-NaploSzoveg $ki
    if ($kod -ne 0) { throw "00_vm_import.ps1 kilépési kód: $kod (napló: $Cel\logs\00_vm_import.log)`n$ki" }
}

# ================================== FUTTATÁS ==================================
Write-Naplo "NordTech telepítő indító – profil: $Profil, gyökér: $Gyoker, VM-ek: $DC $LX $CL $LC, napló: $Naplo, konzol: $Konzol"
# csendes leállás ne maradjon rejtve: ha az előző futás naplója EREDMÉNY-sor nélkül zárult, azt kiírjuk
$elozo = Get-ChildItem $NaploMappa -Filter "indito$Utotag`_*.log" -ErrorAction SilentlyContinue | Where-Object { $_.FullName -ne $Naplo -and $_.Name -notmatch '_osszesites' } | Sort-Object LastWriteTime | Select-Object -Last 1
if ($elozo -and -not (Select-String -Path $elozo.FullName -Pattern 'EREDMÉNY: ' -Quiet)) {
    Write-Naplo "FIGYELMEZTETÉS: az előző futás ($($elozo.Name), utolsó sor: $($elozo.LastWriteTime.ToString('HH:mm:ss'))) EREDMÉNY-sor nélkül szakadt meg (leállították vagy összeomlott)" }
if (-not (Test-Path $Kulcs)) {
    & ssh-keygen -q -t ed25519 -N '""' -C 'nordtech-lab' -f $Kulcs     # Windows PowerShell 5.1: a '""' üres jelszót ad át
    if ($LASTEXITCODE -ne 0) { Write-Naplo 'HIBA: ssh-keygen sikertelen'; exit 1 }
}

Invoke-Lepes '1. VM-ek létrehozása (00_vm_import)' 30 {
    $hiany = @($DC, $CL, $LX) | Where-Object { -not (Test-Vm $_) }
    Invoke-Import -KlonNelkul:(-not (Test-Vm $LC))
    if ($hiany) { "importálva: $($hiany -join ', ')" } else { 'minden VM megvolt' }
}
$L3 = { Wait-Ig { Test-Fut $DC } 60 'DC01 fut'; Initialize-Dc }
$L4 = { Start-Sleep -Seconds 5; Initialize-Lx $LX $PortLX }
$L5 = {
    if (Test-Vm $LC) { return 'megvolt' }
    Stop-Lx $LX $PortLX
    Invoke-Import
    Start-Vm $LX; Wait-Ig { Test-LxElerheto $PortLX } 600 "$LX SSH újraindulás után" 15
    'klón létrehozva'
}
$L6 = {
    Wait-Ig { Test-WinElerheto $DC $CredDC } 900 "$DC guestcontrol" 20 $DC $CredDC
    $c = $null
    foreach ($x in $CredDC) { $d = @(); if ($x[1]) { $d = @('--domain', $x[1]) }
        $e0 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # a sikertelen hitelesítési próba stderr-je ne dobjon kivételt
        [void](Invoke-VBoxIdo 120 (@('guestcontrol', $DC, 'mkdir', '--username', $x[0], '--password', $x[2]) + $d + @('--parents', 'C:\mestermunka-main\forraskod'))); $kod = $LASTEXITCODE; $ErrorActionPreference = $e0
        if ($kod -eq 0) { $c = $x; $cd = $d; break } }
    if (-not $c) { throw "$DC : mappa létrehozása sikertelen" }
    Invoke-VBox guestcontrol $DC copyto --username $c[0] --password $c[2] @cd --recursive --target-directory 'C:\mestermunka-main\forraskod\' (Join-Path $Gyoker 'forraskod\windows') | Out-Null
    Invoke-VBox guestcontrol $DC copyto --username $c[0] --password $c[2] @cd --recursive --target-directory 'C:\mestermunka-main\' (Join-Path $Gyoker 'adatbazis') | Out-Null
    $r = Invoke-Win $DC "Set-Content C:\mestermunka-main\belso_mac.txt '$(Get-BelsoMac $DC)'; if (-not (Test-Path C:\mestermunka-main\forraskod\windows\00_telepites_mind.ps1)) { throw 'hiányzik' }; if (-not (Test-Path C:\mestermunka-main\adatbazis\users.csv)) { throw 'users.csv hiányzik' }" $CredDC 120
    if ($r.Rc -ne 0) { throw (Get-HibaSzoveg "$DC ellenőrzés" $r) }
    'windows + adatbazis'
}
$L7 = {
    [void](Invoke-Lx $PortLX "mkdir -p ~/mestermunka-main/forraskod")
    Copy-Lx $PortLX @((Join-Path $Gyoker 'forraskod\linux')) '~/mestermunka-main/forraskod/'
    Copy-Lx $PortLX @((Join-Path $Gyoker 'adatbazis')) '~/mestermunka-main/'
    $r = Invoke-Lx $PortLX "find ~/mestermunka-main -name '*.sh' -exec sed -i 's/\r$//' {} + && test -f ~/mestermunka-main/adatbazis/users.csv && test -f ~/mestermunka-main/forraskod/linux/00_mind.sh"
    if ($r.Rc -ne 0) { throw "ellenőrzés: $($r.Ki)" }
    'linux + adatbazis'
}
# 8. DC01 00_telepites_mind (SYSTEM feladat) és LNX01 00_mind.sh (Teljes profilban párhuzamosan)
$L8dc = {
    $kod = @'
New-Item -ItemType Directory -Force C:\nt_logs | Out-Null
$n = if (Test-Path C:\nt_logs\allapot.txt) { @(Get-Content C:\nt_logs\allapot.txt).Count } else { 0 }
Set-Content C:\nt_logs\indito_kezdet.txt $n
$a = New-ScheduledTaskAction -Execute powershell.exe -Argument '-NoProfile -ExecutionPolicy Bypass -File "C:\mestermunka-main\forraskod\windows\00_telepites_mind.ps1"'
Register-ScheduledTask NT-Indito -Action $a -User SYSTEM -RunLevel Highest -Force | Out-Null
Start-ScheduledTask NT-Indito
"alapsor=$n"
'@
    $r = Invoke-Win $DC $kod $CredDC 120; if ($r.Rc -ne 0) { throw (Get-HibaSzoveg "$DC indítás" $r) }
    "$DC 00_telepites_mind elindult"
}
$L8lx = {
    $lx = "mkdir -p /var/log/nordtech && n=`$(cat /var/log/nordtech/allapot.txt 2>/dev/null | wc -l) && echo `$n > /var/log/nordtech/indito_kezdet.txt && cd /home/$LinuxFelh/mestermunka-main/forraskod/linux && { nohup setsid bash 00_mind.sh > /var/log/nordtech/indito_00_mind.log 2>&1 < /dev/null & } && echo inditva"
    $r2 = Invoke-Lx $PortLX "sudo -S -p '' bash -c '$lx'" $LinuxJelszo; if ($r2.Rc -ne 0) { throw (Get-HibaSzoveg "$LX indítás" $r2) }
    "$LX 00_mind.sh elindult"
}
$L9 = {
    $k9 = Get-Date
    Wait-Ig {
        $r = Invoke-Lx $PortLX "n=`$(cat /var/log/nordtech/indito_kezdet.txt); tail -n +`$((n+1)) /var/log/nordtech/allapot.txt"
        if ($r.Rc -eq 0 -and $r.Ki -match 'HIBA|IDOTULLEPES') { $script:LxHiba = $r.Ki; return $true }
        if ($r.Rc -eq 0 -and $r.Ki -match 'mind\s+KESZ') { return $true }
        # csendes leállás elleni háló: ha a 00_mind.sh már nem fut, de KESZ/HIBA sem lett, vagy 10 percig nincs első sor
        if ($r.Rc -eq 0 -and (Invoke-Lx $PortLX "pgrep -f '[0]0_mind.sh' >/dev/null").Rc -ne 0) { $script:LxHiba = "a 00_mind.sh kilépett KESZ/HIBA sor nélkül`n$($r.Ki)"; return $true }
        if ($r.Rc -eq 0 -and -not $r.Ki.Trim() -and ((Get-Date) - $k9).TotalSeconds -gt 600) { $script:LxHiba = 'IDOTULLEPES: 10 perc alatt sem jelent meg az első állapotsor'; return $true }
        $false } 3600 "$LX 00_mind.sh" 20
    if ($script:LxHiba) { $t = (Invoke-Lx $PortLX "sudo -S -p '' tail -n 30 /var/log/nordtech/indito_00_mind.log" $LinuxJelszo).Ki; throw "00_mind.sh hiba:`n$($script:LxHiba)`n$t" }
    'mind KESZ'
}
$L10 = {
    $k10 = Get-Date
    Wait-Ig {
        $r = Invoke-Win $DC "`$n=[int](Get-Content C:\nt_logs\indito_kezdet.txt); @(Get-Content C:\nt_logs\allapot.txt) | Select-Object -Skip `$n" $CredDC 120
        if ($r.Rc -ne 0) { return $false }                                    # újraindul / még nem válaszol
        if ($r.Ki -match 'HIBA|IDOTULLEPES') { $script:DcHiba = $r.Ki; return $true }
        $uj = ($r.Ki -split "`n" | Where-Object { $_.Trim() -and $_ -notmatch '^NT_RC=' })
        if (-not $uj) {
            # csendes leállás elleni háló: a feladat már nem fut, nem sikeres kóddal lépett ki, és nincs egyetlen állapotsor sem
            $f = Invoke-Win $DC "`$t = Get-ScheduledTask NT-Indito; `$i = `$t | Get-ScheduledTaskInfo; 'ALLAPOT=' + `$t.State + ' KOD=' + `$i.LastTaskResult" $CredDC 60
            if ($f.Ki -match 'ALLAPOT=(\w+) KOD=(-?\d+)' -and $Matches[1] -ne 'Running' -and @('0', '267009', '267011') -notcontains $Matches[2]) {
                $script:DcHiba = "NT-Indito kilépett állapotsor nélkül, LastTaskResult=$($Matches[2])"; return $true }
            if (((Get-Date) - $k10).TotalSeconds -gt 600) { $script:DcHiba = 'IDOTULLEPES: 10 perc alatt sem jelent meg az első állapotsor'; return $true }
        }
        ($r.Ki -split "`n" | ForEach-Object { $_.Trim() }) -contains 'KESZ' } 7200 "$DC 00_telepites_mind" 30  $DC $CredDC
    $u = Invoke-Win $DC "Unregister-ScheduledTask NT-Indito -Confirm:`$false" $CredDC 60
    if ($u.Rc -ne 0) { Write-Naplo "FIGYELMEZTETÉS: $(Get-HibaSzoveg "$DC NT-Indito feladat törlése" $u)" }   # takarítás: a lépés eredményét nem befolyásolja
    if ($script:DcHiba) { throw "00_telepites_mind hiba: $($script:DcHiba)" }
    # frissítési szabályzat újrafuttatáskor a GPO-ban is (friss telepítésnél a 06 már beállította; a 16. lépés törli)
    $g = Invoke-Win $DC "if (Get-GPO -Name 'Chrome telepites' -ErrorAction SilentlyContinue) { Set-GPRegistryValue -Name 'Chrome telepites' -Key 'HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate\AU' -ValueName 'NoAutoUpdate' -Type DWord -Value 1 | Out-Null; 'GPO NoAutoUpdate = 1' } else { throw 'a Chrome telepites GPO hiányzik' }" $CredDC 300
    if ($g.Rc -ne 0) { throw (Get-HibaSzoveg "$DC GPO frissítés-tiltás" $g) }
    'KESZ'
}
$L11 = {
    Start-Vm $CL
    Wait-Ig { Test-WinElerheto $CL $CredCL } 1800 "$CL guestcontrol" 20 $CL $CredCL
    # A CL01 GA-ját szándékosan NEM igazítjuk: a gyári 7.2.6 élő eltávolítása a futó 32 bites vendégen lefagyasztotta a gépet
    # (mért: 2026-12-14 16:25, előpróba). A guestcontrol a 7.2.6-tal működik; az eltérés naplózva, nem néma.
    $gvCl = ((& $VB guestproperty get $CL /VirtualBox/GuestAdd/Version) -join '' -replace '.*Value:\s*', '').Trim(); $hvCl = ((& $VB --version) -replace 'r\d+.*$', '').Trim()
    if ($gvCl -ne $hvCl) { Write-Naplo "FIGYELMEZTETÉS: $CL GA $gvCl, a VirtualBox $hvCl – szándékosan nem igazítjuk (a visszaléptetés futó 32 bites vendégen lefagyaszt)" }
    # kikapcsolt állapotú pillanatkép a beléptetés előtt (fagyás-feloldáshoz)
    if (-not (Test-ClPillanatkep)) {
        Write-Naplo "$CL : $(Save-Vm $CL)"
        Invoke-VBox snapshot $CL take join-elott --description 'NordTech: a 07_cl01_join előtti állapot (fagyás-feloldáshoz)' | Out-Null
        Write-Naplo "$CL : pillanatkép 'join-elott' kész"
        Start-Vm $CL; Wait-Ig { Test-WinElerheto $CL $CredCL } 1800 "$CL guestcontrol (pillanatkép után)" 20 $CL $CredCL }
    $c = $null
    foreach ($x in $CredCL) { $d = @(); if ($x[1]) { $d = @('--domain', $x[1]) }
        $e0 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'   # a sikertelen hitelesítési próba stderr-je ne dobjon kivételt
        [void](Invoke-VBoxIdo 120 (@('guestcontrol', $CL, 'mkdir', '--username', $x[0], '--password', $x[2]) + $d + @('--parents', 'C:\mestermunka-main\forraskod\windows'))); $kod = $LASTEXITCODE; $ErrorActionPreference = $e0
        if ($kod -eq 0) { $c = $x; $cd = $d; break } }
    if (-not $c) { throw "$CL : mappa létrehozása sikertelen" }
    Invoke-VBox guestcontrol $CL copyto --username $c[0] --password $c[2] @cd --target-directory 'C:\mestermunka-main\forraskod\windows\' (Join-Path $Gyoker 'forraskod\windows\07_cl01_join.ps1') | Out-Null
    $r = Invoke-Win $CL "& powershell -NoProfile -ExecutionPolicy Bypass -File C:\mestermunka-main\forraskod\windows\07_cl01_join.ps1 -Jelszo '$WinJelszo' -BelsoMac '$(Get-BelsoMac $CL)' *>&1 | Out-String; if (`$LASTEXITCODE) { throw `"07 kilépési kód: `$LASTEXITCODE`" }" $CredCL 1500
    # Rc=1: a szkript hibát jelzett; Rc=-1: a kapcsolat megszakadt, mert a 07 a beléptetés után újraindította a gépet
    if ($r.Rc -eq 1) { throw (Get-HibaSzoveg "$CL 07_cl01_join" $r) }
    Write-Naplo "$CL 07_cl01_join kimenet (Rc=$($r.Rc)):`r`n$($r.Ki.Trim())"
    # beléptetés után a gép újraindul: megvárjuk, és tartományi fiókkal ellenőrizzük
    Start-Sleep -Seconds 30
    Wait-Ig { (Invoke-Win $CL "if (-not (Get-CimInstance Win32_ComputerSystem).PartOfDomain) { throw 'nem tag' }" @(, $CredCL[0]) 60).Rc -eq 0 } 1200 "$CL tartományi tagság" 20 $CL $CredCL
    'CL01 a nordtech.local tagja'
}
$L12 = {
    # A GPO-s szoftvertelepítés (gépre rendelt MSI) csak gépindításkor fut: ha a join utáni indításkor a DC nem volt elérhető,
    # vak várakozás helyett 10 perc után egyszer gpupdate + tudatos újraindítás, élő állapotsorral
    $k12 = Get-Date; $script:GpoUjra = $false
    Wait-Ig {
        if ((Invoke-Win $CL "if (-not ((Test-Path `"`$env:ProgramFiles\Google\Chrome\Application\chrome.exe`") -or (Test-Path `"`${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe`"))) { throw 'nincs' }" @(, $CredCL[0]) 60).Rc -eq 0) { return $true }
        if (-not $script:GpoUjra -and ((Get-Date) - $k12).TotalSeconds -gt 600) {
            $script:GpoUjra = $true
            $g = Invoke-Win $CL "gpupdate /target:computer /force | Out-String; shutdown /r /t 10 /c NordTech-GPO" $CredCL 180
            Write-Naplo "$CL : 10 perc után sincs Chrome – gpupdate + újraindítás (Rc=$($g.Rc)): $(($g.Ki -replace '\s+', ' ').Trim())"
        }
        $false } 4500 "Chrome a $CL-en" 30 $CL $CredCL
    # a 07 második futtatása tartományi tagként a nyomtatót állítja be (helyi NT-Nyomtato a \\DC01 megosztására);
    # előtte gpupdate: újrafuttatáskor a frissítés-tiltás (GPO) azonnal érvényes legyen a tesztek idejére
    # újraindulás utáni első guestcontrol-hívás néha kimenet nélkül tér vissza (Rc=-1): legfeljebb 3 próba, 20 s szünettel
    for ($p = 1; $p -le 3; $p++) { $r = Invoke-Win $CL "gpupdate /target:computer /force | Out-Null; & powershell -NoProfile -ExecutionPolicy Bypass -File C:\mestermunka-main\forraskod\windows\07_cl01_join.ps1 -Jelszo '$WinJelszo' -BelsoMac '$(Get-BelsoMac $CL)' *>&1 | Out-String; if (`$LASTEXITCODE) { throw `"07 kilépési kód: `$LASTEXITCODE`" }; if (-not (Get-Printer -Name NT-Nyomtato -ErrorAction SilentlyContinue)) { throw 'nincs NT-Nyomtato' }" @(, $CredCL[0]) 300; if ($r.Rc -eq 0) { break }; Write-Naplo "$CL 07 (nyomtató) $p. próba: Rc=$($r.Rc) $($r.Ki.Trim())"; Start-Sleep -Seconds 20 }
    if ($r.Rc -ne 0) { throw (Get-HibaSzoveg "$CL 07_cl01_join (nyomtató), 3 próba után" $r) }
    # beléptetés + Chrome kész: a 07 előtti pillanatkép már nem kell (hely); a törlés hibája hangos sor, de nem állítja meg a futást
    if (Test-ClPillanatkep) {
        $e0 = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        $ki = (& $VB snapshot $CL delete join-elott 2>&1 | ForEach-Object { "$_" }) -join ' '; $kod = $LASTEXITCODE; $ErrorActionPreference = $e0
        if ($kod -ne 0 -or (Test-ClPillanatkep)) { Write-Naplo "FIGYELMEZTETÉS: $CL 'join-elott' pillanatkép törlése sikertelen (kód $kod): $ki" }
        else { Write-Naplo "$CL : 'join-elott' pillanatkép törölve" } }
    'chrome.exe megvan, NT-Nyomtato beállítva'
}
$L13 = {
    $mentett = Test-Mentett $LC   # Kicsi újrafuttatás: mentett állapotból visszatöltve az óra a mentés idejénél áll
    Start-Vm $LC
    # a klón fix NAT-címét (.5) a 00_vm_import a DHCP-szerver újraindításával élesíti (enélkül dinamikus címet kapott,
    # és a porttovábbítás a .5-re nem ért célba); itt elég az SSH-ra várni
    Write-Naplo "$LC : $(Initialize-Lx $LC $PortLC)"
    if ($mentett) { Set-LxIdo $PortLC $LC }
    Copy-Lx $PortLC @((Join-Path $Gyoker 'forraskod\linux\00_kliens_lnxcl01.sh')) '/tmp/'
    $r = Invoke-Lx $PortLC "sed -i 's/\r$//' /tmp/00_kliens_lnxcl01.sh && sudo -S -p '' bash /tmp/00_kliens_lnxcl01.sh" $LinuxJelszo
    if ($r.Rc -ne 0) { throw (Get-HibaSzoveg "$LC 00_kliens_lnxcl01.sh" $r) }
    Get-UtolsoSor $r.Ki 'KÉSZ'
}
$L14 = {
    # Idézőjel nélkül: a PowerShell 5.1 a natív parancsnak (ssh) átadott belső "-eket elrontja, ettől a jelszó végére
    # egy '%' került, és az Ansible „Incorrect sudo password”-del állt le (H059). A \r-t és a BOM-ot az Invoke-Lx levágja.
    $r = Invoke-Lx $PortLX "read -r P; CEL_JELSZO=`$P HELYI_JELSZO=`$P bash ~/mestermunka-main/forraskod/linux/ansible/futtatas.sh" $LinuxJelszo
    if ($r.Rc -ne 0) { throw (Get-HibaSzoveg "$LX ansible/futtatas.sh" $r) }
    Get-UtolsoSor $r.Ki 'ok=\d+'
}
# A 15. lépés tesztjei: Teljes profilban egyben (Mind); Kicsi profilban páronként (Windows, Linux) és a kereszt-fázisban
function Invoke-Tesztek([string]$Oldal) {
    $parm = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot '02_tesztek.ps1'), '-Cel', $Cel, '-SshPort', $SshPort,
              '-NaploMappa', $NaploMappa, '-WinJelszo', $WinJelszo, '-LinuxFelh', $LinuxFelh, '-LinuxJelszo', $LinuxJelszo, '-Oldal', $Oldal)
    if ($Utotag) { $parm += '-Utotag', $Utotag }
    # háttérfolyamatként: 60 s-onként folyamatsor + befagyás-figyelés (K17 19:24: a DC01 a tesztek alatt fagyott le, 10 percig
    # észrevétlenül, a teszt Rc=-1-gyel bukott); fagyásnál a folyamat leáll és a HIBA megnevezi a gépet
    $si = New-Object Diagnostics.ProcessStartInfo 'powershell.exe'
    $si.Arguments = ($parm | ForEach-Object { if ($_ -eq '' -or $_ -match '[\s"]') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
    $si.UseShellExecute = $false; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true; $si.CreateNoWindow = $true
    $si.StandardOutputEncoding = New-Object Text.UTF8Encoding $false; $si.StandardErrorEncoding = $si.StandardOutputEncoding   # a 02_tesztek UTF-8-ra állítja a kimenetét (42. sor)
    $tp = [Diagnostics.Process]::Start($si); $to = $tp.StandardOutput.ReadToEndAsync(); $te = $tp.StandardError.ReadToEndAsync()
    $tk = Get-Date; $tu = $tk
    try {
        while (-not $tp.WaitForExit(5000)) {
            if (((Get-Date) - $tk).TotalSeconds -ge 3600) { throw "tesztek ($Oldal): 3600 s alatt sem fejeződtek be – leállítva" }
            if (((Get-Date) - $tu).TotalSeconds -ge 60) {
                Write-Naplo "   ... folyamatban: tesztek ($Oldal) ($([int]((Get-Date) - $tk).TotalSeconds) s)"; $tu = Get-Date
                try { Test-Befagyas } catch { throw "BEFAGYAS a tesztek alatt ($Oldal): $($_.Exception.Message)" } }
        }
    } finally { if (-not $tp.HasExited) { try { $tp.Kill() } catch { } } }   # szándékos: közben kiléphetett
    $tp.WaitForExit(); $kod = $tp.ExitCode; $ki = ($to.Result + $te.Result)
    $pass =([regex]::Matches($ki, '(?m)^PASS ')).Count; $fail = ([regex]::Matches($ki, '(?m)^FAIL ')).Count; $script:Ath = ([regex]::Matches($ki, '(?m)^ATHELYEZVE ')).Count
    Write-Naplo "02_tesztek ($Oldal) kimenete (kód: $kod):`r`n$($ki.Trim())"
    $ef = [regex]::Match($ki, '(?m)^(ELŐFELTÉTEL-HIBA|KORNYEZETI HIBA): .*$')
    if ($kod -ne 0 -and $ef.Success) { throw "tesztek ($Oldal): $($ef.Value.Trim())" }
    if ($kod -ne 0) { throw "tesztek ($Oldal): $pass PASS / $fail FAIL, kilépési kód $kod (részletek: $NaploMappa\vegleges$Utotag`_*_T101-T108.txt)" }
    # várt PASS-szám oldalanként (az ATHELYEZVE sor nem PASS): Teljes (Mind) 14 + 23; Kicsi: 14 / 22 / 5
    $vart = @{ Mind = 37; Windows = 14; Linux = 22; Kereszt = 5 }[$Oldal]
    if ($fail -or $pass -ne $vart) { throw "tesztek ($Oldal): $pass PASS / $fail FAIL – várt: $vart PASS / 0 FAIL" }
    $pass
}
# Kicsi profil: a kész pár mentett állapotba kerül (a RAM felszabadul, visszatöltéskor ugyanott folytatódik)
function Save-Vm([string]$n) {
    if (-not (Test-Fut $n)) { return "$n nem fut" }
    # Windows-vendég: mentett állapot helyett szabályos leállítás. Visszatöltés után a vendég VBoxService-e nem fogadott
    # guestcontrol-munkamenetet ("Failed to accept session ... VERR_NOT_FOUND", mért: DC01-KICSI, 10 perc), hidegindítás után 82 s-mal igen.
    if ($n -eq $DC -or $n -eq $CL) {
        $c = if ($n -eq $DC) { $CredDC } else { $CredCL }
        $r = Invoke-Win $n 'shutdown.exe /s /t 5 /f /d p:0:0 | Out-String; "shutdown kód: $LASTEXITCODE"' $c 120
        # mért: telepítés utáni első leállás 8,5 perc (K16, 7.1.16, a vendég komponens-karbantartása); korlát ennek ~2,5-szerese
        $k = Get-Date; $h = $k.AddSeconds(1300); $f = $k.AddSeconds(650); $u = $k
        while ((Test-Fut $n) -and (Get-Date) -lt $h) {
            Start-Sleep -Seconds 5
            if (((Get-Date) - $u).TotalSeconds -ge 60) { Write-Naplo "   ... $n leállás folyamatban, $([int]((Get-Date) - $k).TotalSeconds) s"; $u = Get-Date }
            # az időkorlát felénél: ha még fut és valóban áll (nem dolgozik) -> feloldás, utána a maradék idő
            if ((Get-Date) -ge $f -and (Test-Fut $n) -and -not (Test-Halad $n)) { [void](Resolve-Elakadas $n 'leállítás'); $f = $h } }
        if (Test-Fut $n) { throw "$n a leállító parancs után $([int]((Get-Date) - $k).TotalSeconds) s-mal is fut (Rc=$($r.Rc): $(($r.Ki -replace '\s+', ' ').Trim()))" }
        return "$n leállítva ($([int]((Get-Date) - $k).TotalSeconds) s)"
    }
    Invoke-VBox controlvm $n savestate | Out-Null
    $st = ((& $VB showvminfo $n --machinereadable) -match '^VMState=') -replace '^VMState="(.*)"$', '$1'
    if ($st -ne 'saved') { throw "$n mentése után az állapot: $st (várt: saved)" }
    "$n mentve"
}
# Visszatöltött Linux gépen az óra a mentés pillanatán áll (az Ubuntu OVA-ban nincs Guest Additions): a gazdagép idejére állítjuk
function Test-Mentett([string]$n) { (Test-Vm $n) -and [bool]((& $VB showvminfo $n --machinereadable) -match '^VMState="saved"') }
function Set-LxIdo([int]$Port, [string]$Vm) {
    $r = Invoke-Lx $Port "sudo -S -p '' date -u -s @$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) >/dev/null && date '+%F %T'" $LinuxJelszo 60
    if ($r.Rc -ne 0) { throw (Get-HibaSzoveg "$Vm óra beállítása" $r) }
    Write-Naplo "$Vm : óra a gazdagéphez igazítva ($($r.Ki.Trim()))"
}
# Visszatöltött Windows gépen az órát a Guest Additions állítja be; ellenőrizzük (Kerberos: legfeljebb 5 perc eltérés megengedett)
function Test-WinIdo([string]$Vm, [object[]]$Cred) {
    for ($p = 1; $p -le 6; $p++) {
        $r = Invoke-Win $Vm '[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()' $Cred 60
        if ($r.Rc -eq 0 -and $r.Ki -match '(\d{10})') {
            $elt = [Math]::Abs([long]$Matches[1] - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
            if ($elt -le 60) { return "$Vm órája rendben (eltérés: $elt s)" }
            Write-Naplo "$Vm : az óra még $elt s-mal eltér (a Guest Additions igazítja), újra 10 s múlva"
        }
        Start-Sleep -Seconds 10
    }
    throw "$Vm órája 1 perc alatt sem állt be a gazdagép idejére (Kerberos-hibát okozna)"
}

if (-not $Kicsi) {
Invoke-Lepes "2. $DC és $LX indítása" 3 { Start-Vm $DC; Start-Vm $LX; '' }
Invoke-Lepes "3. $DC vendég-előkészítés (Guest Additions)" 20 $L3
Invoke-Lepes "4. $LX vendég-előkészítés (SSH)" 15 $L4
Invoke-Lepes "5. $LC klón (ha hiányzik)" 10 $L5
Invoke-Lepes "6. Szkriptek bemásolása: $DC" 5 $L6
Invoke-Lepes "7. Szkriptek bemásolása: $LX" 3 $L7
Invoke-Lepes "8. Telepítés indítása: $DC 00_telepites_mind + $LX 00_mind.sh" 2 { [void](& $L8dc); [void](& $L8lx); 'mindkettő elindult' }
Invoke-Lepes "9. $LX 00_mind.sh befejezése" 20 $L9
Invoke-Lepes "10. $DC 00_telepites_mind befejezése" 60 $L10
Invoke-Lepes "11. $CL indítása, 07_cl01_join" 20 $L11
Invoke-Lepes "12. $CL Chrome a GPO-ból, nyomtató" 15 $L12
Invoke-Lepes "13. $LC indítása, 00_kliens_lnxcl01.sh" 10 $L13
Invoke-Lepes "14. Ansible ($LX -> $LC)" 5 $L14
if ($NemTesztel) { [void]$Osszes.Add([pscustomobject]@{ Lepes = '15. Tesztek (02_tesztek.ps1)'; Ido = '-'; Eredmeny = 'KIHAGYVA (-NemTesztel)' }) }
else { Invoke-Lepes "15. Tesztek: T101–T109 (02_tesztek.ps1)" 15 { $p = Invoke-Tesztek 'Mind'; "$p PASS / 0 FAIL – vegleges$Utotag`_windows_T101-T108.txt, vegleges$Utotag`_linux_T101-T108.txt" } }
} else {
# ============ Kicsi profil (8 GB RAM): páronként, egyszerre legfeljebb egy szerver + kliens pár (vagy a két szerver) fut ============
# A fázis: Windows-pár (DC01 + CL01) -> mentés; B fázis: Linux-pár (LNX01 + LNXCL01) -> mentés;
# C fázis: kereszt-ellenőrzés a két szerverről (DC01 visszatöltve + LNX01); a végén mind a négy VM mentett állapotban.
# Újrafuttatás hibás Kicsi-futás után: az előző futásból futva maradt Linux-gépeket előbb mentjük (8 GB-on egyszerre egy pár fér el)
foreach ($v in $LX, $LC) { if (Test-Vm $v) { Write-Naplo (Save-Vm $v) } }
Invoke-Lepes "2. $DC indítása (A fázis: Windows-pár)" 3 { Start-Vm $DC; '' }
Invoke-Lepes "3. $DC vendég-előkészítés (Guest Additions)" 20 $L3
Invoke-Lepes "6. Szkriptek bemásolása: $DC" 5 $L6
Invoke-Lepes "8. Telepítés indítása: $DC 00_telepites_mind" 2 $L8dc
Invoke-Lepes "10. $DC 00_telepites_mind befejezése" 60 $L10
Invoke-Lepes "11. $CL indítása, 07_cl01_join" 20 $L11
Invoke-Lepes "12. $CL Chrome a GPO-ból, nyomtató" 15 $L12
if (-not $NemTesztel) { Invoke-Lepes "12/b. Tesztek: Windows-oldal ($DC + $CL)" 5 { $script:WinPass = Invoke-Tesztek 'Windows'; $script:WinAth = $script:Ath; "$($script:WinPass) PASS / 0 FAIL, ATHELYEZVE: $($script:WinAth) – vegleges$Utotag`_windows_T101-T108.txt" } } else { [void]$Osszes.Add([pscustomobject]@{ Lepes = '12/b. Tesztek: Windows-oldal'; Ido = '-'; Eredmeny = 'KIHAGYVA (-NemTesztel)' }) }
Invoke-Lepes "12/c. Windows-pár leállítása" 8 { $m = @((Save-Vm $CL), (Save-Vm $DC)); "$($m -join ', ') – szabad RAM: $(Get-SzabadMb) MB" }
Invoke-Lepes "2/b. $LX indítása (B fázis: Linux-pár)" 3 { $m = Test-Mentett $LX; Start-Vm $LX
    if ($m) { Wait-Ig { Test-LxElerheto $PortLX } 300 "$LX SSH (visszatöltés után)" 15; Set-LxIdo $PortLX $LX }; '' }
Invoke-Lepes "4. $LX vendég-előkészítés (SSH)" 15 $L4
Invoke-Lepes "5. $LC klón (ha hiányzik)" 10 $L5
Invoke-Lepes "7. Szkriptek bemásolása: $LX" 3 $L7
Invoke-Lepes "8/b. Telepítés indítása: $LX 00_mind.sh" 2 $L8lx
Invoke-Lepes "9. $LX 00_mind.sh befejezése" 20 $L9
Invoke-Lepes "13. $LC indítása, 00_kliens_lnxcl01.sh" 10 $L13
Invoke-Lepes "14. Ansible ($LX -> $LC)" 5 $L14
if (-not $NemTesztel) { Invoke-Lepes "15. Tesztek: Linux-oldal ($LX + $LC)" 15 { $script:LxPass = Invoke-Tesztek 'Linux'; $script:LxAth = $script:Ath; "$($script:LxPass) PASS / 0 FAIL, ATHELYEZVE: $($script:LxAth) – vegleges$Utotag`_linux_T101-T108.txt" } } else { [void]$Osszes.Add([pscustomobject]@{ Lepes = '15. Tesztek: Linux-oldal'; Ido = '-'; Eredmeny = 'KIHAGYVA (-NemTesztel)' }) }
Invoke-Lepes "15/b. $LC mentett állapotba" 2 { "$(Save-Vm $LC) – szabad RAM: $(Get-SzabadMb) MB" }
Invoke-Lepes "15/c. Kereszt-fázis: $DC visszatöltése ($LX fut)" 5 {
    Start-Vm $DC
    Wait-Ig { Test-WinElerheto $DC $CredDC } 1500 "$DC guestcontrol (visszatöltés után)" 15 $DC $CredDC
    Test-WinIdo $DC $CredDC
}
if (-not $NemTesztel) { Invoke-Lepes "15/d. Tesztek: kereszt-ellenőrzés a szerverekről ($DC + $LX)" 5 {
    $p = Invoke-Tesztek 'Kereszt'
    "$p PASS / 0 FAIL (kereszt) – összesen: $($script:WinPass + $script:LxPass + $p) PASS / 0 FAIL, áthelyezve: $($script:WinAth + $script:LxAth) (a kereszt-fázis pótolta) – vegleges$Utotag`_kereszt_T101-T108.txt" } } else { [void]$Osszes.Add([pscustomobject]@{ Lepes = '15/d. Tesztek: kereszt-ellenőrzés'; Ido = '-'; Eredmeny = 'KIHAGYVA (-NemTesztel)' }) }
}

# 16. Frissítési szabályzat: a telepítés és a tesztek alatt tiltott automatikus frissítést a sikeres futás végén
# visszaengedjük (a rendszer utólag magától frissülhet; mi nem indítunk frissítést). Hibás futásnál a tiltás marad.
if ($Hibas) { Write-Naplo 'Az automatikus frissítés tiltva MARAD (a futás hibával szakadt meg; félkész telepítésre ne induljon frissítés)' }
Invoke-Lepes "16. Automatikus frissítés visszaengedése (Linux + Windows)" 3 {
    $ki = @(); $hibak = @()      # minden gépet megpróbálunk; a hibákat a végén egyben jelezzük
    $VLinux = {
    foreach ($x in @(@($LX, $PortLX), @($LC, $PortLC))) {
        try {
            if (-not (Test-Fut $x[0])) { Start-Vm $x[0]; Wait-Ig { Test-LxElerheto $x[1] } 300 "$($x[0]) SSH" 15; if ($Kicsi) { Set-LxIdo $x[1] $x[0] } }
            Copy-Lx $x[1] @((Join-Path $Gyoker 'forraskod\linux\frissites_visszaengedes.sh')) '/tmp/'
            $r = Invoke-Lx $x[1] "sed -i 's/\r$//' /tmp/frissites_visszaengedes.sh && sudo -S -p '' bash /tmp/frissites_visszaengedes.sh" $LinuxJelszo 120
            Write-Naplo "$($x[0]) : $($r.Ki.Trim())"
            if ($r.Rc -ne 0 -or $r.Ki -notmatch 'FRISSITES_OK') { throw (Get-HibaSzoveg "$($x[0]) visszaengedés" $r) }
            $ki += "$($x[0]) OK"
        } catch { $hibak += "$($_.Exception.Message)"; Write-Naplo "HIBA: $($_.Exception.Message)" }
    }
    }
    $VDc = {
    $w = Invoke-Win $DC @'
Remove-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -Name NoAutoUpdate -ErrorAction SilentlyContinue
Remove-GPRegistryValue -Name 'Chrome telepites' -Key 'HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate\AU' -ValueName 'NoAutoUpdate' -ErrorAction SilentlyContinue | Out-Null
if ((Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -ErrorAction SilentlyContinue).NoAutoUpdate) { throw 'DC01: NoAutoUpdate maradt' }
if (Get-GPRegistryValue -Name 'Chrome telepites' -Key 'HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate\AU' -ValueName 'NoAutoUpdate' -ErrorAction SilentlyContinue) { throw 'GPO: NoAutoUpdate maradt' }
'DC01 + GPO OK'
'@ $CredDC 120
    if ($w.Rc -eq 0) { $ki += 'DC01 + GPO OK' } else { $hibak += (Get-HibaSzoveg "$DC visszaengedés" $w); Write-Naplo "HIBA: $($hibak[-1])" }
    }
    $VCl = {
    if (Test-Fut $CL) {
        $c = Invoke-Win $CL @'
gpupdate /target:computer /force | Out-Null
$e = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -ErrorAction SilentlyContinue).NoAutoUpdate
if ($e) { throw "CL01: NoAutoUpdate = $e maradt a gpupdate után" }
'CL01: NoAutoUpdate nincs (gpupdate után)'
'@ $CredCL 300
        if ($c.Rc -eq 0) { $ki += 'CL01 OK (gpupdate)' } else { $hibak += (Get-HibaSzoveg "$CL visszaengedés" $c); Write-Naplo "HIBA: $($hibak[-1])" }
    } else { $ki += 'CL01 NEM ELLENŐRIZVE (áll; a GPO-ból a következő indításkor)' }
    }
    if ($Kicsi) {
        # egyszerre legfeljebb egy pár: DC01 (+ LNX01 fut) -> LNX01 mentve -> CL01 visszatöltve (Windows-pár, 4608 MB) -> mindkettő mentve -> Linux-pár
        . $VDc; $ki += Save-Vm $LX
        try { Start-Vm $CL; Wait-Ig { Test-WinElerheto $CL $CredCL } 1500 "$CL guestcontrol (visszatöltés után)" 15 $CL $CredCL; Write-Naplo (Test-WinIdo $CL $CredCL) }
        catch { $hibak += "$($_.Exception.Message)"; Write-Naplo "HIBA: $($_.Exception.Message)" }
        . $VCl; $ki += Save-Vm $CL; $ki += Save-Vm $DC
        . $VLinux; $ki += Save-Vm $LX; $ki += Save-Vm $LC
    } else { . $VLinux; . $VDc; . $VCl }
    if ($hibak) { throw "visszaengedés hibás: $($hibak -join ' | ') (sikeres: $($ki -join ', '))" }
    $ki -join ', '
}

# ---------------- Összesítés ----------------
# záró állapot: a négy VM állapota és a szabad RAM (Kicsi profilban félig mentett / futó keverék se maradjon jelzés nélkül)
$za = foreach ($n in @($DC, $CL, $LX, $LC)) { "$n=$(if (Test-Vm $n) { ((& $VB showvminfo $n --machinereadable) -match '^VMState=') -replace '^VMState="(.*)"$', '$1' } else { 'nincs' })" }
Write-Naplo "ZÁRÓ ÁLLAPOT: $($za -join ', '); szabad RAM: $(Get-SzabadMb) MB"
Write-Naplo "Naplóból kimaradt sorok (fájlzár): $($script:NaploVeszett)"
Write-Naplo "FELOLDÁS összesen (valóban álló gép): $($script:FeloldDb) esemény, ebből utána haladt: $($script:FeloldOk)"
Write-Naplo "FELOLDÁS (pillanatkép) összesen ($CL): $($script:ResetDb)"
$tabla = $Osszes | Format-Table -AutoSize -Wrap | Out-String -Width 220
Write-Naplo "ÖSSZESÍTÉS`r`n$tabla"
$md = Join-Path $NaploMappa "indito$Utotag`_$Bely`_osszesites.md"
$sorok = @("# Indító összesítés ($Bely)", '', '| Lépés | Idő | Eredmény |', '|---|---|---|') + ($Osszes | ForEach-Object { "| $($_.Lepes) | $($_.Ido) | $(($_.Eredmeny -replace '\r?\n', ' ') -replace '\|', '/') |" }) + @('', "Elakadás-feloldás (pause/resume, valóban álló gép): $($script:FeloldDb) esemény, ebből utána haladt: $($script:FeloldOk)", "Naplóból kimaradt sorok (fájlzár): $($script:NaploVeszett)")
[IO.File]::WriteAllLines($md, $sorok, (New-Object Text.UTF8Encoding $true))
if ($Hibas) { Write-Naplo 'EREDMÉNY: HIBA (részletek fent)'; try { Stop-Transcript | Out-Null } catch {}; exit 1 }
Write-Naplo 'EREDMÉNY: minden lépés OK'
try { Stop-Transcript | Out-Null } catch {}   # szándékos: ha nem indult el, nincs mit leállítani
exit 0
