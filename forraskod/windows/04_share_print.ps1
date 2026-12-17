<#
  04_share_print.ps1 – Fájlmegosztás AD-csoport jogokkal + nyomtatókiszolgáló a DC01-en
  NordTech Kft. vizsgaremek – Windows Server 2022

  Megosztások (C:\Megosztas):
    \\DC01\Kozos    – minden osztály (G_Iroda, G_Penzugy, G_Gyartas) olvas és ír
    \\DC01\Penzugy  – CSAK a G_Penzugy csoport (a többiek be sem léphetnek)
  Nyomtató: \\DC01\NT-Nyomtato – megosztott hálózati nyomtató, közzétéve az AD-ben.
  Előfeltétel: 01_ad.ps1 kész (léteznek a G_* csoportok).

  A beépített fiókokat SID-del adjuk meg, mert a magyar Windowsban a nevük lokalizált
  (pl. "Rendszergazdák"). S-1-5-32-544 = Rendszergazdák, S-1-5-18 = SYSTEM.
#>

$ErrorActionPreference = 'Stop'

$Alap       = 'C:\Megosztas'
$Rendszergazdak = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value

# Megosztás definíciók: név -> AD-csoportok, amelyek módosíthatnak
$Megosztasok = [ordered]@{
    'Kozos'   = @('NORDTECH\G_Iroda', 'NORDTECH\G_Penzugy', 'NORDTECH\G_Gyartas')
    'Penzugy' = @('NORDTECH\G_Penzugy')
}

# ================= FÁJLMEGOSZTÁS =================
Install-WindowsFeature FS-FileServer | Out-Null

foreach ($Nev in $Megosztasok.Keys) {
    $Ut = Join-Path $Alap $Nev
    $Csoportok = $Megosztasok[$Nev]
    New-Item -Path $Ut -ItemType Directory -Force | Out-Null

    # NTFS-jogok: öröklés kikapcsolása, csak Rendszergazdák + SYSTEM (teljes) és a csoport(ok) (módosítás)
    $Jogok = @('*S-1-5-32-544:(OI)(CI)F', '*S-1-5-18:(OI)(CI)F')
    foreach ($Cs in $Csoportok) { $Jogok += "${Cs}:(OI)(CI)M" }
    icacls $Ut /inheritance:r /grant:r $Jogok | Out-Null

    # SMB-megosztás: megosztási szinten a csoport "Change", rendszergazdák "Full";
    # a tényleges jogot az NTFS-jog szűkíti. Hozzáférés-alapú felsorolás: aki nem jogosult, nem is látja.
    if (-not (Get-SmbShare -Name $Nev -ErrorAction SilentlyContinue)) {
        New-SmbShare -Name $Nev -Path $Ut -FullAccess $Rendszergazdak -ChangeAccess $Csoportok `
            -FolderEnumerationMode AccessBased -Description "NordTech $Nev mappa" | Out-Null
    }
    Write-Host "Megosztás kész: \\$env:COMPUTERNAME\$Nev  ($($Csoportok -join ', '))" -ForegroundColor Green
}

# ================= NYOMTATÓKISZOLGÁLÓ =================
$Nyomtato   = 'NT-Nyomtato'
# A prototípusban nincs fizikai nyomtató, ezért a megosztott nyomtató egy helyi FÁJLPORTRA
# nyomtat (C:\Nyomtatas\nt-nyomtato.prn): a feladat ténylegesen lefut, a sor kiürül, és a fájl
# időbélyege/mérete igazolja a nyomtatást. (A korábbi, nem létező 10.1.100.50 hálózati portra
# küldött feladat "Error, Printing, Retained" állapotban ragadt, mert a 9100-as port nem válaszolt.)
# Éles környezetben itt a hálózati nyomtató TCP/IP portja állna (Add-PrinterPort -PrinterHostAddress).
$NyomtatoMappa = 'C:\Nyomtatas'
$PortNev       = Join-Path $NyomtatoMappa 'nt-nyomtato.prn'
$RegiPortok    = @('IP_10.1.100.50', 'NUL:')   # korábbi változatok portjai
$Illeszto      = 'Generic / Text Only'         # beépített illesztőprogram (minden Windowsban megvan)

Install-WindowsFeature Print-Server -IncludeManagementTools | Out-Null

New-Item -ItemType Directory -Path $NyomtatoMappa -Force | Out-Null
# A hálózatról (\\DC01\NT-Nyomtato) érkező feladatot a nyomtatásisor-kezelő a beküldő felhasználó nevében írja a fájlportra:
# a hitelesített felhasználók módosíthassák a mappát és a .prn fájlt (S-1-5-11 = Authenticated Users, nyelvfüggetlen)
icacls $NyomtatoMappa /grant '*S-1-5-11:(OI)(CI)M' /T | Out-Null
if ($LASTEXITCODE -ne 0) { throw "icacls hiba ($NyomtatoMappa): $LASTEXITCODE" }
if (-not (Get-PrinterPort -Name $PortNev -ErrorAction SilentlyContinue)) {
    Add-PrinterPort -Name $PortNev                 # helyi port (Local Port monitor): fájlba ír
}
if (-not (Get-PrinterDriver -Name $Illeszto -ErrorAction SilentlyContinue)) {
    Add-PrinterDriver -Name $Illeszto
}
$Meglevo = Get-Printer -Name $Nyomtato -ErrorAction SilentlyContinue
if (-not $Meglevo) {
    # -Shared: megosztva a hálózaton; -Published: közzétéve az AD-ben (kliensek kereséssel megtalálják)
    Add-Printer -Name $Nyomtato -DriverName $Illeszto -PortName $PortNev `
        -Shared -ShareName $Nyomtato -Published -Location 'Budapest HQ, szerverterem'
} elseif ($Meglevo.PortName -ne $PortNev) {
    # régebbi telepítés: átállítás a fájlportra, a beragadt feladatok törlése
    Set-Printer -Name $Nyomtato -PortName $PortNev
    Write-Host "Nyomtató átállítva: $PortNev" -ForegroundColor Yellow
}
# Beragadt (hibás) feladatok törlése; ha a sorkezelő nem engedi, újraindítjuk
Get-PrintJob -PrinterName $Nyomtato -ErrorAction SilentlyContinue |
    Where-Object { $_.JobStatus -match 'Error|Retained' } | Remove-PrintJob -ErrorAction SilentlyContinue
if (Get-PrintJob -PrinterName $Nyomtato -ErrorAction SilentlyContinue | Where-Object { $_.JobStatus -match 'Error|Retained' }) {
    Restart-Service Spooler -Force
    Get-PrintJob -PrinterName $Nyomtato -ErrorAction SilentlyContinue | Remove-PrintJob
}
foreach ($Regi in $RegiPortok) {
    if ((Get-PrinterPort -Name $Regi -ErrorAction SilentlyContinue) -and -not (Get-Printer | Where-Object PortName -eq $Regi)) {
        try { Remove-PrinterPort -Name $Regi -ErrorAction Stop }
        catch { Write-Warning "A régi $Regi port nem törölhető (nem akadályozza a működést): $_" }
    }
}
# Nyomtatási napló (PrintService Operational, 307-es esemény = sikeres nyomtatás) bekapcsolása
$Naplo = Get-WinEvent -ListLog 'Microsoft-Windows-PrintService/Operational'
if (-not $Naplo.IsEnabled) { $Naplo.IsEnabled = $true; $Naplo.SaveChanges() }
Write-Host "Nyomtató kész: \\$env:COMPUTERNAME\$Nyomtato" -ForegroundColor Green

Write-Host 'Ellenőrzés: Get-SmbShare; Get-SmbShareAccess Penzugy; Get-Printer' -ForegroundColor Cyan
Write-Host 'Kliensen (CL01): szabo.eva eléri a \\DC01\Penzugy-t, kovacs.anna NEM.' -ForegroundColor Cyan
