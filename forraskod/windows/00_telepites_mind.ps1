<#
  00_telepites_mind.ps1 – A DC01 teljes, automatikus telepítése egyetlen indítással
  NordTech Kft. vizsgaremek – Windows Server 2022

  Használat (egyszer, rendszergazdai PowerShellben):
    Set-ExecutionPolicy -Scope Process Bypass -Force
    C:\mestermunka-main\forraskod\windows\00_telepites_mind.ps1

  Működés:
    - "NT-Telepites" ütemezett feladatként (SYSTEM, gépinduláskor) regisztrálja önmagát, így a
      01_ad.ps1 okozta újraindítások után magától folytatja;
    - sorban futtatja: 01_ad (amíg kész nincs) -> 02_dhcp -> 03_iis -> 04_share_print -> 05_backup -> 06_gpo_software;
    - minden lépés külön PowerShell-folyamatban fut, saját naplóval: C:\nt_logs\<lépés>.log;
    - sikeres lépés után C:\nt_logs\<lépés>.kesz jelzőfájl (következő futáskor kimarad);
    - állapot: C:\nt_logs\allapot.txt (idő, lépés, OK / HIBA / IDOTULLEPES), a végén "KESZ";
    - ha minden kész, törli az ütemezett feladatot.
  Hiba vagy időtúllépés esetén megáll; a következő gépinduláskor a feladat újrapróbálja.
#>

$ErrorActionPreference = 'Stop'

$Mappa      = $PSScriptRoot                     # a szkriptek ebből a mappából futnak
$NaploMappa = 'C:\nt_logs'
$Allapot    = Join-Path $NaploMappa 'allapot.txt'
$Feladat    = 'NT-Telepites'
$OuNordTech = 'OU=NordTech,DC=nordtech,DC=local'

# Lépések és időkorlátok (perc) – kb. a várható idő kétszerese
$Lepesek = [ordered]@{
    '02_dhcp'         = 15
    '03_iis'          = 15
    '04_share_print'  = 15
    '05_backup'       = 15
    '06_gpo_software' = 30
}

New-Item -Path $NaploMappa -ItemType Directory -Force | Out-Null
Start-Transcript -Path (Join-Path $NaploMappa '00_telepites_mind.log') -Append | Out-Null
# Frissítési szabályzat (jóváhagyott döntés): a telepítés és a tesztek IDEJÉRE nincs automatikus Windows Update
# (ne induljon frissítés, ami a telepítést / a teszteket megakasztja). Csak a házirend-kulcs: a wuauserv marad, a
# szerepkörök a helyi forrásból települnek. A kliensekre ugyanezt a 'Chrome telepites' GPO állítja (06). A sikeres
# tesztek után az indító (01_telepites_indito.ps1, 16. lépés) visszaengedi; mi nem indítunk frissítést.
$wu = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU'
New-Item -Path $wu -Force | Out-Null
Set-ItemProperty -Path $wu -Name NoAutoUpdate -Type DWord -Value 1
# Újrafuttatáskor a GPO-értéket az indító állítja vissza (10. lépés): itt, SYSTEM-ként a GPO-hívás egyszer 13 percig
# állt (2026-12-13, indito-TESZT_121336), rendszergazdaként ugyanez 1 s.

function Write-Allapot([string]$Lepes, [string]$Eredmeny) {
    $Sor = '{0}  {1,-16} {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Lepes, $Eredmeny
    Add-Content -Path $Allapot -Value $Sor -Encoding UTF8
    Write-Host $Sor -ForegroundColor Cyan
}

function Stop-Telepites([int]$Kod) {
    Stop-Transcript | Out-Null
    exit $Kod
}

# Bármely váratlan (el nem kapott) hiba: HIBA sor az állapotfájlba és kilépési kód 1 – így a hiba akkor sem marad
# csendes, ha egy lépés előtt / között történik (az indító az állapotfájlban a HIBA szót figyeli)
trap {
    Write-Allapot '00_telepites' "HIBA: $($_.Exception.Message) ($($_.InvocationInfo.ScriptLineNumber). sor)"
    Stop-Telepites 1
}

# Egy lépés futtatása külön folyamatban, naplózva. Visszatérés: 'OK', 'HIBA' vagy 'IDOTULLEPES'
function Invoke-Lepes([string]$Nev, [int]$Perc) {
    $Szkript = Join-Path $Mappa "$Nev.ps1"
    $Naplo   = Join-Path $NaploMappa "$Nev.log"
    Write-Allapot $Nev 'INDUL'
    # A gyerekfolyamat naplóz (Start-Transcript), és 0/1 kilépési kódot ad
    $Parancs = @"
Start-Transcript -Path '$Naplo' -Append | Out-Null
`$kod = 0
try { & '$Szkript' } catch { Write-Host "HIBA: `$_" -ForegroundColor Red; `$kod = 1 }
Stop-Transcript | Out-Null
exit `$kod
"@
    $Kodolt = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($Parancs))
    $P = Start-Process -FilePath 'powershell.exe' -NoNewWindow -PassThru `
        -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $Kodolt
    $null = $P.Handle                               # enélkül az ExitCode üres maradhat (PS 5.1)
    if (-not $P.WaitForExit($Perc * 60 * 1000)) {
        return 'IDOTULLEPES'                        # a folyamatot NEM állítjuk le (pl. dcpromo)
    }
    if ($P.ExitCode -eq 0) { return 'OK' } else { return 'HIBA' }
}

# Vár, amíg az AD válaszol (Get-ADDomain), legfeljebb $Perc percig
function Wait-AD([int]$Perc = 15) {
    $Hatarido = (Get-Date).AddMinutes($Perc)
    while ((Get-Date) -lt $Hatarido) {
        try { Get-ADDomain -ErrorAction Stop | Out-Null; return $true } catch { Start-Sleep -Seconds 10 }
    }
    return $false
}

# 01_ad kész: a gép tartományvezérlő ÉS létezik az OU=NordTech
function Test-AdKesz {
    if ((Get-CimInstance Win32_ComputerSystem).DomainRole -lt 4) { return $false }
    if (-not (Wait-AD 15)) { return $false }
    try { Get-ADOrganizationalUnit -Identity $OuNordTech -ErrorAction Stop | Out-Null; return $true } catch { return $false }
}

# Függőben lévő újraindítás: átnevezés vagy lefutott dcpromo (ntds.dit van, de még nem DC)
function Test-UjrainditasKell {
    $CN  = 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName'
    $Akt = (Get-ItemProperty "$CN\ActiveComputerName").ComputerName
    $Uj  = (Get-ItemProperty "$CN\ComputerName").ComputerName
    if ($Akt -ne $Uj) { return $true }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { return $true }
    if ((Get-CimInstance Win32_ComputerSystem).DomainRole -lt 4 -and (Test-Path 'C:\Windows\NTDS\ntds.dit')) { return $true }
    return $false
}

# ---- 0. Ütemezett feladat: gépinduláskor SYSTEM-ként folytatja ----
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Rendszergazdaként futtasd!'
}
if (-not (Get-ScheduledTask -TaskName $Feladat -ErrorAction SilentlyContinue)) {
    $Muvelet = New-ScheduledTaskAction -Execute 'powershell.exe' `
        -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    $Inditas = New-ScheduledTaskTrigger -AtStartup
    $Fiok    = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $Beall   = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
        -ExecutionTimeLimit (New-TimeSpan -Hours 6)
    Register-ScheduledTask -TaskName $Feladat -Action $Muvelet -Trigger $Inditas -Principal $Fiok `
        -Settings $Beall -Force | Out-Null
    Write-Allapot '00_telepites' "Ütemezett feladat regisztrálva: $Feladat"
}

# ---- 1. 01_ad: többször fut (IP+név -> AD DS erdő -> DNS/OU/felhasználók) ----
$Jelzo = Join-Path $NaploMappa '01_ad.kesz'
if (-not (Test-Path $Jelzo)) {
    # Legalább egyszer mindig lefut (kész tartományon is: a DNS-javításokat, felhasználókat újra ellenőrzi)
    $Proba = 0
    do {
        $Proba++
        if ($Proba -gt 3) { Write-Allapot '01_ad' 'HIBA (3 futás után sem kész)'; Stop-Telepites 1 }
        $Eredmeny = Invoke-Lepes '01_ad' 30
        if ($Eredmeny -eq 'IDOTULLEPES') { Write-Allapot '01_ad' 'IDOTULLEPES'; Stop-Telepites 1 }
        if (Test-UjrainditasKell) {
            # A 01_ad maga indítja újra a gépet; a feladat induláskor folytatja.
            Write-Allapot '01_ad' 'UJRAINDITAS (folytatás gépinduláskor)'
            Start-Sleep -Seconds 300                # ha 5 perc múlva sem indult újra, újraindítjuk
            Restart-Computer -Force
            Stop-Telepites 0
        }
        if ($Eredmeny -ne 'OK') { Write-Allapot '01_ad' 'HIBA'; Stop-Telepites 1 }
    } while (-not (Test-AdKesz))
    New-Item -Path $Jelzo -ItemType File -Force | Out-Null
    Write-Allapot '01_ad' 'OK'
}

# ---- 2. Többi lépés: csak ha az AD már válaszol ----
Import-Module ActiveDirectory
if (-not (Wait-AD 15)) { Write-Allapot 'AD' 'IDOTULLEPES (Get-ADDomain 15 perc alatt sem válaszolt)'; Stop-Telepites 1 }

foreach ($Nev in $Lepesek.Keys) {
    $Jelzo = Join-Path $NaploMappa "$Nev.kesz"
    if (Test-Path $Jelzo) { continue }               # korábban már elkészült
    $Eredmeny = Invoke-Lepes $Nev $Lepesek[$Nev]
    Write-Allapot $Nev $Eredmeny
    if ($Eredmeny -ne 'OK') { Stop-Telepites 1 }      # hiba / időtúllépés: megállunk, napló: C:\nt_logs\$Nev.log
    New-Item -Path $Jelzo -ItemType File -Force | Out-Null
}

# ---- 3. Kész: az ütemezett feladat törlése ----
Unregister-ScheduledTask -TaskName $Feladat -Confirm:$false -ErrorAction SilentlyContinue
Add-Content -Path $Allapot -Value 'KESZ' -Encoding UTF8
Write-Host 'KESZ: a DC01 minden lépése lefutott. Következő: CL01-en 07_cl01_join.ps1' -ForegroundColor Green
Stop-Telepites 0
