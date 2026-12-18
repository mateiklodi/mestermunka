<#
  07_cl01_join.ps1 – CL01 kliens átnevezése és beléptetése a nordtech.local tartományba
  NordTech Kft. vizsgaremek – Windows 10 kliens (CL01)

  Futtatás a CL01-en, helyi rendszergazdaként (a DC01 telepítése után):
    Set-ExecutionPolicy -Scope Process Bypass -Force
    .\07_cl01_join.ps1
  Lépések: DNS -> DC01, várakozás a tartományvezérlő SRV-rekordjára, átnevezés CL01-re és
  beléptetés az OU=Szamitogepek egységbe (jelszókérés nélkül), majd újraindítás.
  Ha a gép már tagja a tartománynak, csak a nyomtatót állítja be (NT-Nyomtato a \\DC01 megosztására; második futtatás). Napló: C:\nt_logs\07_cl01_join.log
#>

param(
    [string]$DcIP           = '10.1.100.10',
    [string]$Felhasznalo    = 'NORDTECH\Rendszergazda',   # magyar telepítésen a beépített rendszergazda neve
    [string]$Jelszo         = 'Jelszo1',                  # vizsgalabor demó jelszó (éles környezetben tilos így tárolni)
    [string]$InterfaceAlias = 'Ethernet',
    [string]$BelsoMac       = ''                          # a belső hálós kártya MAC-címe (az indító adja át)
)

$ErrorActionPreference = 'Stop'

# Hálókártya-típus váltása után a Windows új nevet ad a kártyáknak (pl. Ethernet 3/4): ilyenkor a belső kártyát MAC alapján keressük
if ($BelsoMac) {
    $InterfaceAlias = (Get-NetAdapter | Where-Object { ($_.MacAddress -replace '-', '') -eq ($BelsoMac -replace '[-:]', '') }).Name
    if (-not $InterfaceAlias) { throw "Nincs $BelsoMac MAC-című hálókártya" }
}

$Domain = 'nordtech.local'
$GepNev = 'CL01'
$OU     = 'OU=Szamitogepek,OU=NordTech,DC=nordtech,DC=local'
$Srv    = "_ldap._tcp.dc._msdcs.$Domain"

New-Item -Path 'C:\nt_logs' -ItemType Directory -Force | Out-Null
Start-Transcript -Path 'C:\nt_logs\07_cl01_join.log' -Append | Out-Null

# 0. Névfeloldás és útvonal: a belső kártya az elsődleges (DC01 DNS), a NAT-kártya a saját DHCP-s
#    NAT-feloldóját (10.0.x.1) tartja meg és nem regisztrál. A DC01-et kérdezni a NAT-kártyáról nem lehet
#    (a csomag a NAT felé menne ki): így minden névfeloldás 12 s volt, és a Windows „nincs internet”-et jelzett.
#    A belső kártya nem visz alapértelmezett utat (a 10.1.100.1 csak a Packet Tracerben létezik), az internet a NAT-on megy.
Get-NetAdapter | Where-Object Name -ne $InterfaceAlias | ForEach-Object {
    Set-DnsClientServerAddress -InterfaceAlias $_.Name -ResetServerAddresses
    Set-DnsClient -InterfaceAlias $_.Name -RegisterThisConnectionsAddress $false
    Set-NetIPInterface -InterfaceAlias $_.Name -AddressFamily IPv4 -InterfaceMetric 50
}
Set-NetIPInterface -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -InterfaceMetric 10 -IgnoreDefaultRoutes Enabled
Clear-DnsClientCache

# 1. Már tartománytag? Akkor nincs teendő.
$Gep = Get-CimInstance Win32_ComputerSystem
if ($Gep.PartOfDomain -and $Gep.Domain -eq $Domain) {
    Write-Host "A gép ($env:COMPUTERNAME) már tagja a(z) $Domain tartománynak." -ForegroundColor Green
    # Nyomtató: a CL01 32 bites, a DC01 megosztott nyomtatójához csak 64 bites illesztő van, ezért a Point and Print
    # kapcsolat (\\DC01\NT-Nyomtato hozzáadása) nem működik. Helyette helyi nyomtató a beépített x86 „Generic / Text Only”
    # illesztővel, amelynek portja a megosztás: a feladat a DC01 sorába kerül (ott 307-es esemény, .prn fájl).
    # Minden felhasználó erre nyomtat; ismételt futtatáskor nem változik semmi.
    $Illeszto = 'Generic / Text Only'; $Port = '\\DC01\NT-Nyomtato'
    if (-not (Get-PrinterDriver -Name $Illeszto -ErrorAction SilentlyContinue)) { Add-PrinterDriver -Name $Illeszto }   # szándékos: a hiány nem hiba
    if (-not (Get-PrinterPort -Name $Port -ErrorAction SilentlyContinue)) { Add-PrinterPort -Name $Port }
    if (-not (Get-Printer -Name 'NT-Nyomtato' -ErrorAction SilentlyContinue)) {
        Add-Printer -Name 'NT-Nyomtato' -DriverName $Illeszto -PortName $Port
    }
    Write-Host "Nyomtató kész: NT-Nyomtato -> $Port" -ForegroundColor Green
    Stop-Transcript | Out-Null
    return
}

# 2. DNS-kiszolgáló: a DC01 (enélkül nem található meg a tartomány)
Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses $DcIP

# 3. Várakozás, amíg a tartományvezérlő SRV-rekordja feloldható (max. 15 perc)
$Hatarido = (Get-Date).AddMinutes(15)
while ($true) {
    Clear-DnsClientCache
    try { Resolve-DnsName -Name $Srv -Type SRV -DnsOnly -ErrorAction Stop | Out-Null; break } catch { }
    if ((Get-Date) -gt $Hatarido) {
        Stop-Transcript | Out-Null
        throw "A $Srv rekord 15 perc alatt sem oldható fel a $DcIP kiszolgálón. Fut a DC01 és kész a 00_telepites_mind.ps1?"
    }
    Write-Host "Várakozás a tartományvezérlőre ($Srv)..." -ForegroundColor Yellow
    Start-Sleep -Seconds 10
}

# 4. Átnevezés + beléptetés egy lépésben, PSCredential-lel (nincs jelszókérés)
$Hitelesites = New-Object System.Management.Automation.PSCredential($Felhasznalo,
    (ConvertTo-SecureString $Jelszo -AsPlainText -Force))
$Param = @{ DomainName = $Domain; OUPath = $OU; Credential = $Hitelesites; Force = $true }
if ($env:COMPUTERNAME -ne $GepNev) { $Param.NewName = $GepNev }
Add-Computer @Param
Write-Host "Beléptetve: $GepNev -> $Domain ($OU). Újraindítás..." -ForegroundColor Green
Write-Host 'Újraindítás után a GPO feltelepíti a Chrome-ot (ellenőrzés: gpresult /r).' -ForegroundColor Cyan

Stop-Transcript | Out-Null
Restart-Computer -Force
