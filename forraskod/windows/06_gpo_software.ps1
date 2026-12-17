<#
  06_gpo_software.ps1 – Automatikus szoftvertelepítés csoportházirenddel (GPO): Google Chrome MSI -> CL01
  NordTech Kft. vizsgaremek – Windows Server 2022

  Működés: a "Chrome telepites" GPO az OU=Szamitogepek egységre van csatolva. Az ebben az OU-ban lévő
  gépek (CL01) a következő újraindításkor, még a bejelentkezés előtt, a \\DC01\Telepitok megosztásból
  feltelepítik a Chrome-ot: a GPO gépindítási szkriptje csendben (msiexec /qn) telepíti az MSI-t.

  A szkript elkészíti: telepítő-megosztás + MSI, GPO, csatolás, "várjon a hálózatra" beállítás, CL01 áthelyezése,
  gépindítási szkript. Kézi lépés nincs.
  Előfeltétel: 01_ad.ps1 kész; a CL01 be van léptetve a tartományba (README).
#>

$ErrorActionPreference = 'Stop'

$DomainDN  = 'DC=nordtech,DC=local'
$CelOU     = "OU=Szamitogepek,OU=NordTech,$DomainDN"
$GpoNev    = 'Chrome telepites'
$Mappa     = 'C:\Telepitok'
$Megosztas = 'Telepitok'
$Msi       = 'googlechromestandaloneenterprise.msi'      # 32 bites MSI: a CL01 Windows 10 LTSC x86 (64 bites MSI nem települne)
$MsiUrl    = "https://dl.google.com/dl/chrome/install/$Msi"   # Google hivatalos vállalati (MSI) telepítője

Install-WindowsFeature GPMC | Out-Null
Import-Module GroupPolicy
Import-Module ActiveDirectory

# 1. Telepítő-megosztás. Olvasási jog: Hitelesített felhasználók (S-1-5-11) – ebbe a számítógépfiókok is
#    beletartoznak, és a telepítést a gép (SYSTEM) végzi, még bejelentkezés előtt.
$Hitelesitett   = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-11').Translate([Security.Principal.NTAccount]).Value
$Rendszergazdak = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544').Translate([Security.Principal.NTAccount]).Value
New-Item -Path $Mappa -ItemType Directory -Force | Out-Null
if (-not (Get-SmbShare -Name $Megosztas -ErrorAction SilentlyContinue)) {
    New-SmbShare -Name $Megosztas -Path $Mappa -ReadAccess $Hitelesitett -FullAccess $Rendszergazdak `
        -Description 'GPO szoftvertelepites (MSI)' | Out-Null
}

# 2. Chrome MSI letöltése (a 2. NAT hálókártyán át van internet). Ha nincs net: másold kézzel a C:\Telepitok mappába.
$MsiUt = Join-Path $Mappa $Msi
if (-not (Test-Path $MsiUt)) {
    Write-Host 'Chrome MSI letöltése...' -ForegroundColor Cyan
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'   # a folyamatjelző nélkül sokszor gyorsabb a letöltés
    try {
        Invoke-WebRequest -Uri $MsiUrl -OutFile $MsiUt -UseBasicParsing -TimeoutSec 600
    } catch {
        # Laborhálózatban a tanúsítvány-visszavonási lista (CRL) gyakran nem érhető el, ilyenkor
        # az Invoke-WebRequest megakad/hibázik. Tartalék: curl.exe a visszavonás-ellenőrzés kihagyásával.
        Remove-Item $MsiUt -Force -ErrorAction SilentlyContinue
        curl.exe -s -S -L --ssl-no-revoke -o $MsiUt $MsiUrl
    }
    # Ellenőrzés: a fájl a Google digitális aláírásával rendelkezzen
    $Alairas = Get-AuthenticodeSignature $MsiUt
    if ($Alairas.Status -ne 'Valid' -or $Alairas.SignerCertificate.Subject -notmatch 'O=Google LLC') {
        Remove-Item $MsiUt -Force
        throw "A letöltött MSI aláírása nem érvényes ($($Alairas.Status)) – töltsd le kézzel a C:\Telepitok mappába."
    }
}

# 3. GPO létrehozása és csatolása a Szamitogepek OU-ra
$Gpo = Get-GPO -Name $GpoNev -ErrorAction SilentlyContinue
if (-not $Gpo) { $Gpo = New-GPO -Name $GpoNev -Comment 'Google Chrome automatikus telepitese a kliensekre' }
if ((Get-GPInheritance -Target $CelOU).GpoLinks.DisplayName -notcontains $GpoNev) {
    New-GPLink -Name $GpoNev -Target $CelOU -LinkEnabled Yes | Out-Null
}

# 4. "Mindig várjon a hálózatra a számítógép indításakor" – enélkül a gép gyakran a hálózat előtt
#    dolgozza fel a házirendet, és a telepítés csak a 2–3. újraindításkor történne meg.
Set-GPRegistryValue -Name $GpoNev -Key 'HKLM\Software\Policies\Microsoft\Windows NT\CurrentVersion\Winlogon' `
    -ValueName 'SyncForegroundPolicy' -Type DWord -Value 1 | Out-Null
# Frissítési szabályzat: a klienseken se legyen automatikus Windows Update a telepítés és a tesztek idején
# (a sikeres tesztek után az indító 16. lépése törli ezt az értéket a GPO-ból)
Set-GPRegistryValue -Name $GpoNev -Key 'HKLM\Software\Policies\Microsoft\Windows\WindowsUpdate\AU' `
    -ValueName 'NoAutoUpdate' -Type DWord -Value 1 | Out-Null

# 5. CL01 áthelyezése a Szamitogepek OU-ba (ha már be van léptetve)
$Kliens = Get-ADComputer -Filter "Name -eq 'CL01'"
if ($Kliens -and $Kliens.DistinguishedName -notlike "*$CelOU") {
    Move-ADObject -Identity $Kliens.DistinguishedName -TargetPath $CelOU
    Write-Host 'CL01 áthelyezve: OU=Szamitogepek' -ForegroundColor Green
}

# 6. Gépindítási szkript a GPO-ban (TELJESEN AUTOMATIKUS, kézi lépés nélkül):
#    a CL01 minden induláskor, bejelentkezés előtt (SYSTEM-ként) lefuttatja; ha még nincs Chrome,
#    csendben feltelepíti az MSI-t a megosztásból (msiexec /qn). A szoftvertelepítési csomagot
#    (Szoftvertelepítés -> Hozzárendelt) nem lehet PowerShellből felvenni, ezért ezt a módszert használjuk.
$Guid      = '{' + $Gpo.Id.ToString().ToUpper() + '}'
$GpoMappa  = "C:\Windows\SYSVOL\domain\Policies\$Guid\Machine\Scripts"
$Szkript   = 'chrome_telepites.cmd'
New-Item -Path "$GpoMappa\Startup" -ItemType Directory -Force | Out-Null
@"
@echo off
rem NordTech: Google Chrome automatikus telepitese (GPO gepinditasi szkript)
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" exit /b 0
if exist "%ProgramFiles(x86)%\Google\Chrome\Application\chrome.exe" exit /b 0
msiexec /i "\\DC01\$Megosztas\$Msi" /qn /norestart /l*v "%windir%\Temp\chrome_gpo_telepites.log"
"@ | Set-Content -Path "$GpoMappa\Startup\$Szkript" -Encoding Ascii
# scripts.ini (UTF-16 kódolás kell): 0. indítási szkript
"[Startup]`r`n0CmdLine=$Szkript`r`n0Parameters=`r`n" | Set-Content -Path "$GpoMappa\scripts.ini" -Encoding Unicode

# A GPO-nak "tudnia kell", hogy van benne Szkriptek-bővítmény (gPCMachineExtensionNames, GUID szerint rendezve)
$GpoAD   = "CN=$Guid,CN=Policies,CN=System,$DomainDN"
$Bovitm  = (Get-ADObject $GpoAD -Properties gPCMachineExtensionNames).gPCMachineExtensionNames
$Csoport = @([regex]::Matches("$Bovitm", '\[[^\]]+\]') | ForEach-Object Value)
$Szkr    = '[{42B5FAAE-6536-11D2-AE5A-0000F87571E3}{40B6664F-4972-11D1-A7CA-0000F87571E3}]'
if ($Csoport -notcontains $Szkr) {
    $Uj = (@($Csoport) + $Szkr | Sort-Object) -join ''
    Set-ADObject $GpoAD -Replace @{ gPCMachineExtensionNames = $Uj }
}
# Verziószám növelése (a kliens csak akkor tölti le újra a GPO-t): a Set-GPRegistryValue ezt elvégzi
Set-GPRegistryValue -Name $GpoNev -Key 'HKLM\Software\NordTech' -ValueName 'ChromeGpoVerzio' `
    -Type String -Value (Get-Date -Format s) | Out-Null

Write-Host "Kész: '$GpoNev' GPO -> gépindítási szkript ($Szkript): msiexec /i \\DC01\$Megosztas\$Msi /qn" -ForegroundColor Cyan
Write-Host 'CL01-en: gpupdate /force, majd újraindítás -> a Chrome bejelentkezés előtt feltelepül.' -ForegroundColor Cyan
Write-Host "Ellenőrzés CL01-en: gpresult /r (a '$GpoNev' alkalmazva), C:\Program Files\Google\Chrome" -ForegroundColor Cyan
