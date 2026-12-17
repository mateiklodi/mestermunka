<#
  03_bemutato_valtas.ps1 – Bemutató-váltó a Kicsi (8 GB RAM-os) profilhoz
  NordTech Kft. vizsgaremek – Windows gazdagép, VirtualBox 7.x; a 01_telepites_indito.ps1 -Profil Kicsi után.

    powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\03_bemutato_valtas.ps1 -Mod Windows
    powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\03_bemutato_valtas.ps1 -Mod Linux
    powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\03_bemutato_valtas.ps1 -Mod Kereszt
    powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\03_bemutato_valtas.ps1 -Mod Mentes

  -Mod Windows : DC01 + CL01 fut (tartomány, DHCP, IIS, megosztás, nyomtatás, GPO), a többi mentett állapotban
  -Mod Linux   : LNX01 + LNXCL01 fut (LDAP, Kea, BIND, Apache, Samba, CUPS, mentés, Ansible)
  -Mod Kereszt : DC01 + LNX01 fut (a két oldal közti DNS-továbbítás, web, DHCP split-scope a szerverekről)
  -Mod Mentes  : minden futó NordTech VM mentett állapotba (a RAM felszabadul)
  Lépések: a nem kért futó gépeket mentett állapotba teszi (ellenőrzi, hogy "saved"), a kérteket elindítja / visszatölti
  (indítás előtt szabad RAM-ellenőrzés), megvárja, hogy válaszoljanak, a visszatöltött Linux gépek óráját a gazdagéphez
  igazítja, a Windows gépeken ellenőrzi az órát (Kerberos), végül kiírja, mi fut. Kilépési kód: 0 OK, 1 hiba.
#>
param(
    [Parameter(Mandatory)][ValidateSet('Windows', 'Linux', 'Kereszt', 'Mentes')][string]$Mod,
    [string]$Cel         = '',   # alap: <a projekt gyökérmappájának meghajtója>\VMs
    [string]$Utotag      = '',
    [int]   $SshPort     = 2223,
    [string]$WinJelszo   = 'Jelszo1',
    [string]$LinuxFelh   = 'rendszergazda',
    [string]$LinuxJelszo = 'Ab12345!'
)
$ErrorActionPreference = 'Stop'
$Gyoker = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if (-not $Cel) { $Cel = Join-Path (Split-Path $Gyoker -Qualifier) 'VMs' }
$VB = @($env:VBOX_MSI_INSTALL_PATH, (Join-Path $env:ProgramFiles 'Oracle\VirtualBox')) | Where-Object { $_ -and (Test-Path (Join-Path $_ 'VBoxManage.exe')) } |
      ForEach-Object { Join-Path $_ 'VBoxManage.exe' } | Select-Object -First 1
if (-not $VB) { $c = Get-Command VBoxManage.exe -ErrorAction SilentlyContinue; if ($c) { $VB = $c.Source } }
if (-not $VB) { Write-Host 'HIBA: nem található a VBoxManage.exe' -ForegroundColor Red; exit 1 }
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
$Tmp = Join-Path $Cel 'tmp'; New-Item -ItemType Directory -Force $Tmp | Out-Null; $env:TEMP = $Tmp; $env:TMP = $Tmp
$Kulcs = Join-Path $Cel 'labkey\nordtech_lab'
$DC = "DC01$Utotag"; $CL = "CL01$Utotag"; $LX = "LNX01$Utotag"; $LC = "LNXCL01$Utotag"
$Port = @{ $LX = $SshPort; $LC = $SshPort + 1 }
$Cel4 = switch ($Mod) { 'Windows' { $DC, $CL } 'Linux' { $LX, $LC } 'Kereszt' { $DC, $LX } default { @() } }
# Kemény időkorlátos VBoxManage-hívás: befagyott vendégnél a guestcontrol saját --timeout-ja nem érvényesül, a hívás
# korlát nélkül blokkolt (mért: 2026-12-13, CL01-KICSI, 19 perc csend). Lejáratkor a folyamatot leállítjuk, naplózunk, kód 124.
function Invoke-VBoxIdo([int]$Mp, [string[]]$A) {
    $si = New-Object Diagnostics.ProcessStartInfo $VB
    $si.Arguments = ($A | ForEach-Object { if ($_ -eq '' -or $_ -match '[\s"]') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
    $si.UseShellExecute = $false; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true; $si.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($si); $o = $p.StandardOutput.ReadToEndAsync(); $h = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($Mp * 1000)) {
        try { $p.Kill() } catch { }   # szándékos: közben kiléphetett
        Write-Sor "IDŐKORLÁT: VBoxManage $($A[0..2] -join ' ') $Mp s alatt sem tért vissza – leállítva (befagyott vendég?)"
        $global:LASTEXITCODE = 124; return "IDŐKORLÁT ($Mp s): VBoxManage $($A[0..2] -join ' ')"
    }
    $p.WaitForExit(); $global:LASTEXITCODE = $p.ExitCode; return ($o.Result + $h.Result)
}
function Write-Sor([string]$s) { Write-Host "$(Get-Date -Format HH:mm:ss)  $s" }
function Get-Allapot([string]$n) { ((& $VB showvminfo $n --machinereadable) -match '^VMState=') -replace '^VMState="(.*)"$', '$1' }
function Get-SzabadMb { [int](Get-CimInstance Win32_PerfFormattedData_PerfOS_Memory).AvailableMBytes }
function Invoke-VB { $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'; $k = & $VB @args 2>&1 | ForEach-Object { "$_" } | Out-String
    $kod = $LASTEXITCODE; $ErrorActionPreference = $e; if ($kod -ne 0) { throw "VBoxManage $($args[0..1] -join ' ') -> $kod : $($k.Trim())" } }
function Invoke-Ssh([string]$Vm, [string]$Parancs, [AllowNull()][string]$Bemenet = $null) {
    $o = @('-i', $Kulcs, '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no', '-o', "UserKnownHostsFile=$(Join-Path (Split-Path $Kulcs) 'known_hosts')", '-o', 'ConnectTimeout=10', '-o', 'LogLevel=ERROR')
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    # a csövön átadott jelszó elejéről a BOM-ot, végéről a \r-t a vendégen levágjuk (UTF-8 kódlapú konzolból ezek is átmennek)
    if ($Bemenet) { $ki = $Bemenet | & ssh @o -p $Port[$Vm] "$LinuxFelh@127.0.0.1" "sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r`$//' | { $Parancs; }" 2>&1 | ForEach-Object { "$_" } | Out-String }
    else { $ki = & ssh @o -p $Port[$Vm] "$LinuxFelh@127.0.0.1" $Parancs 2>&1 | ForEach-Object { "$_" } | Out-String }
    $rc = $LASTEXITCODE; $ErrorActionPreference = $e; [pscustomobject]@{ Rc = $rc; Ki = $ki.Trim() }
}
# a parancs Base64-ben megy át (a guestcontrol argumentum-átadása a zárójeleket elrontja: mért)
$IdoKod = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()'))
# a közvetlenül indított shutdown.exe-t a vendég nem hajtotta végre (mért); PowerShellen át igen
$LeallKod = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes('shutdown.exe /s /t 5 /f /d p:0:0; "kod: $LASTEXITCODE"'))
function Get-WinIdo([string]$Vm) {
    # a vendég órája Unix-időben; a gazdagépi VBoxManage 7.1.6 'guestcontrol run' hibája (#22175) miatt legfeljebb 3 próba
    foreach ($p in 1..3) {
        $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        $ki = Invoke-VBoxIdo 120 @('guestcontrol', $Vm, 'run', '--username', 'Rendszergazda', '--password', $WinJelszo, '--domain', 'nordtech', '--timeout', '60000', '--wait-stdout',
            '--exe', 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe', '--', 'powershell.exe', '-NoProfile', '-NonInteractive', '-EncodedCommand', $IdoKod)
        $ErrorActionPreference = $e
        if ($ki -match '(?m)^\s*(\d{10})\s*$') { return [long]$Matches[1] }
        Start-Sleep -Seconds 10
    }
    return $null
}
$hiba = @()
try {
    $osszes = @($DC, $CL, $LX, $LC) | Where-Object { (& $VB list vms) -match "^`"$([regex]::Escape($_))`" " }
    if ($osszes.Count -lt 4) { throw "hiányzó VM: $((@($DC, $CL, $LX, $LC) | Where-Object { $osszes -notcontains $_ }) -join ', ') – előbb: 01_telepites_indito.ps1 -Profil Kicsi" }
    # 1. a nem kért futó gépek: Linux mentett állapotba, Windows leállítva (előbb a kliensek)
    foreach ($n in @($CL, $LC, $DC, $LX)) {
        if ($Cel4 -contains $n -or (Get-Allapot $n) -ne 'running') { continue }
        if ($n -eq $DC -or $n -eq $CL) {
            # Windows: mentett állapot helyett szabályos leállítás (visszatöltés után a guestcontrol nem működött, hidegindítás után igen)
            Write-Sor "$n leállítása..."
            # a guestcontrol-munkamenet a frissen indult DC01-en néha nem jön létre (mért): legfeljebb 3 próba, próbánként 150 s várakozás
            foreach ($p in 1..3) {
                [void](Invoke-VBoxIdo 120 @('guestcontrol', $n, 'run', '--username', 'Rendszergazda', '--password', $WinJelszo, '--domain', 'nordtech',
                    '--timeout', '60000', '--wait-stdout', '--exe', 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe', '--', 'powershell.exe', '-NoProfile', '-NonInteractive', '-EncodedCommand', $LeallKod))
                $h = (Get-Date).AddSeconds(150); while ((Get-Allapot $n) -eq 'running' -and (Get-Date) -lt $h) { Start-Sleep -Seconds 5 }
                if ((Get-Allapot $n) -ne 'running') { break }
                Write-Sor "$n még fut – leállítás újra ($($p + 1). próba)"
            }
            $a = Get-Allapot $n; if ($a -ne 'poweroff') { throw "$n leállítása után az állapot: $a (várt: poweroff)" }
            Write-Sor "$n leállítva"; continue
        }
        Write-Sor "$n mentése..."; Invoke-VB controlvm $n savestate
        $a = Get-Allapot $n; if ($a -ne 'saved') { throw "$n mentése után az állapot: $a (várt: saved)" }
        Write-Sor "$n mentve"
    }
    # 2. a kértek indítása / visszatöltése (előbb a szerver), szabad RAM-ellenőrzéssel
    foreach ($n in $Cel4) {
        $a = Get-Allapot $n
        if ($a -eq 'running') { Write-Sor "$n már fut"; continue }
        $kell = [int]((& $VB showvminfo $n --machinereadable | Select-String '^memory=(\d+)').Matches[0].Groups[1].Value) + 512
        $sz = Get-SzabadMb; if ($sz -lt $kell) { throw "$n nem indul: kevés a szabad RAM ($sz MB, kell: $kell MB) – zárj be más programokat" }
        Write-Sor "$n $(if ($a -eq 'saved') { 'visszatöltése' } else { 'indítása' }) (szabad RAM: $sz MB)..."; Invoke-VB startvm $n --type headless
        # 3. megvárjuk, hogy válaszoljon
        $h = (Get-Date).AddSeconds(600)
        if ($n -eq $LX -or $n -eq $LC) {
            while ((Invoke-Ssh $n 'true').Rc -ne 0) { if ((Get-Date) -gt $h) { throw "$n SSH 10 perc alatt sem válaszolt" }; Start-Sleep -Seconds 10 }
            # mentett állapotból az óra a mentés pillanatán áll (nincs Guest Additions): a gazdagép idejére állítjuk
            $r = Invoke-Ssh $n "sudo -S -p '' date -u -s @$([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) >/dev/null && date '+%F %T'" $LinuxJelszo
            if ($r.Rc -ne 0) { throw "$n óra beállítása sikertelen: $($r.Ki)" }
            Write-Sor "$n válaszol (SSH), óra a gazdagéphez igazítva: $($r.Ki)"
        } else {
            while ($true) {
                $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
                [void](Invoke-VBoxIdo 60 @('guestcontrol', $n, 'stat', '--username', 'Rendszergazda', '--password', $WinJelszo, '--domain', 'nordtech', 'C:\Windows')); $k = $LASTEXITCODE; $ErrorActionPreference = $e
                if ($k -eq 0) { break }; if ((Get-Date) -gt $h) { throw "$n 10 perc alatt sem válaszolt (guestcontrol)" }; Start-Sleep -Seconds 10
            }
            # az órát a Guest Additions állítja be visszatöltéskor; Kerberos miatt ellenőrizzük (legfeljebb 60 s eltérés)
            $elt = $null
            foreach ($p in 1..6) { $t = Get-WinIdo $n; if ($t) { $elt = [Math]::Abs($t - [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()); if ($elt -le 60) { break } }; Start-Sleep -Seconds 10 }
            if ($null -eq $elt) { throw "$n órája nem kérdezhető le" }
            if ($elt -gt 60) { throw "$n órája $elt s-mal eltér a gazdagéptől (Kerberos-hibát okozna)" }
            Write-Sor "$n válaszol (guestcontrol), óra rendben (eltérés: $elt s)"
        }
    }
} catch { $hiba += "$($_.Exception.Message)" }
Write-Host ''
foreach ($n in @($DC, $CL, $LX, $LC)) { Write-Host ("  {0,-16} {1}" -f $n, (Get-Allapot $n)) }
Write-Host "  szabad RAM: $(Get-SzabadMb) MB"
if ($hiba) { $hiba | ForEach-Object { Write-Host "HIBA: $_" -ForegroundColor Red }; exit 1 }
Write-Host "Bemutató-mód: $Mod – kész." -ForegroundColor Green
exit 0
