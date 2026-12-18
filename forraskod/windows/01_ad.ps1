<#
  01_ad.ps1 – Active Directory + DNS (nordtech.local) a DC01-en
  NordTech Kft. vizsgaremek – Windows Server 2022

  A szkriptet TÖBBSZÖR kell futtatni (rendszergazdaként), mert közben újraindul a gép:
    1. futás: fix IP-cím + gépnév (DC01) beállítása -> újraindulás
    2. futás: AD DS szerepkör telepítése + új erdő (nordtech.local) -> újraindulás
    3. futás: DNS kiegészítés (fordított zóna, rekordok, továbbító) + OU-k, csoportok, felhasználók a users.csv-ből
  Minden lépés ellenőrzi, hogy kész-e már, így bármikor újra futtatható.
#>

param(
    [string]$InterfaceAlias = 'Ethernet'   # a VirtualBox 1. hálókártyája = NT-LAN belső hálózat
)

$ErrorActionPreference = 'Stop'

# Hálókártya-típus váltása után a Windows új nevet ad a kártyáknak (pl. Ethernet 3/4): az indító a belső kártya
# MAC-címét a belso_mac.txt-be írja, ilyenkor a kártyát ez alapján keressük
$MacFajl = Join-Path $PSScriptRoot '..\..\belso_mac.txt'
if (Test-Path $MacFajl) {
    $Mac = (Get-Content $MacFajl -Raw).Trim() -replace '[-:]', ''
    $InterfaceAlias = (Get-NetAdapter | Where-Object { ($_.MacAddress -replace '-', '') -eq $Mac }).Name
    if (-not $InterfaceAlias) { throw "Nincs $Mac MAC-című hálókártya" }
}

# ---- Alapadatok (adatbazis/inventory.yaml -> vm_lab) ----
$Domain       = 'nordtech.local'
$NetBIOS      = 'NORDTECH'
$DomainDN     = 'DC=nordtech,DC=local'
$GepNev       = 'DC01'
$IP           = '10.1.100.10'
$Prefix       = 24
$Atjaro       = '10.1.100.1'
$DsrmJelszo   = ConvertTo-SecureString 'Admin123!' -AsPlainText -Force   # vizsga-demó jelszó (DSRM helyreállítási mód)
$CsvUt        = Join-Path $PSScriptRoot '..\..\adatbazis\users.csv'

# Szerepkör: 4 vagy 5 = tartományvezérlő
$Szerep = (Get-CimInstance Win32_ComputerSystem).DomainRole

# ================= 1. LÉPÉS: fix IP + gépnév =================
if ($Szerep -lt 4) {
    # Fix IP-cím, ha még nincs beállítva
    if (-not (Get-NetIPAddress -InterfaceAlias $InterfaceAlias -IPAddress $IP -ErrorAction SilentlyContinue)) {
        Write-Host "Fix IP beállítása: $IP/$Prefix" -ForegroundColor Cyan
        Set-NetIPInterface -InterfaceAlias $InterfaceAlias -Dhcp Disabled
        Get-NetIPAddress -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Remove-NetIPAddress -Confirm:$false
        New-NetIPAddress -InterfaceAlias $InterfaceAlias -IPAddress $IP -PrefixLength $Prefix -DefaultGateway $Atjaro | Out-Null
    }
    # DNS-kiszolgáló: saját maga (a DC egyben DNS-szerver is lesz)
    Set-DnsClientServerAddress -InterfaceAlias $InterfaceAlias -ServerAddresses '127.0.0.1'

    # Gépnév -> DC01 (újraindítás kell)
    if ($env:COMPUTERNAME -ne $GepNev) {
        Write-Host "Gépnév átnevezése: $GepNev, majd újraindulás. Utána futtasd újra a szkriptet!" -ForegroundColor Yellow
        Rename-Computer -NewName $GepNev -Restart
        return
    }

    # ================= 2. LÉPÉS: AD DS + új erdő =================
    Write-Host 'AD DS és DNS szerepkör telepítése...' -ForegroundColor Cyan
    Install-WindowsFeature AD-Domain-Services, DNS -IncludeManagementTools | Out-Null

    Write-Host "Új erdő létrehozása: $Domain (a gép magától újraindul). Utána futtasd újra a szkriptet!" -ForegroundColor Yellow
    Install-ADDSForest `
        -DomainName $Domain `
        -DomainNetbiosName $NetBIOS `
        -InstallDns `
        -SafeModeAdministratorPassword $DsrmJelszo `
        -Force
    return
}

# ================= 3. LÉPÉS: DNS + OU-k, csoportok, felhasználók =================
Import-Module ActiveDirectory
Import-Module DnsServer

# Újraindítás után az AD webszolgáltatás (ADWS) csak pár perc múlva válaszol: megvárjuk (max. 15 perc)
$Hatarido = (Get-Date).AddMinutes(15)
while ($true) {
    try { Get-ADDomain -ErrorAction Stop | Out-Null; break } catch { }
    if ((Get-Date) -gt $Hatarido) {
        throw 'Az Active Directory 15 perc alatt sem válaszolt (Get-ADDomain). Ellenőrizd az ADWS és NTDS szolgáltatást, majd futtasd újra a szkriptet!'
    }
    Write-Host 'Várakozás az Active Directory indulására (ADWS)...' -ForegroundColor Yellow
    Start-Sleep -Seconds 10
}

# --- DNS: az AD-integrált nordtech.local zóna a telepítéskor létrejött; kiegészítjük ---
# Fordított zóna (IP -> név), AD-integrált
if (-not (Get-DnsServerZone -Name '100.1.10.in-addr.arpa' -ErrorAction SilentlyContinue)) {
    Add-DnsServerPrimaryZone -NetworkId '10.1.100.0/24' -ReplicationScope Forest
}
# A-rekordok + PTR: Linux szerver, Linux kliens, intranet (IIS)
$Rekordok = @{ 'lnx01' = '10.1.100.20'; 'lnxcl01' = '10.1.100.30'; 'intranet' = '10.1.100.10' }
foreach ($nev in $Rekordok.Keys) {
    if (-not (Get-DnsServerResourceRecord -ZoneName $Domain -Name $nev -ErrorAction SilentlyContinue)) {
        if ($nev -eq 'intranet') {
            # az intranet a DC01 alias-címe: PTR-t NEM kap, a 10-es PTR a dc01-re mutasson
            Add-DnsServerResourceRecordA -ZoneName $Domain -Name $nev -IPv4Address $Rekordok[$nev]
        } else {
            Add-DnsServerResourceRecordA -ZoneName $Domain -Name $nev -IPv4Address $Rekordok[$nev] -CreatePtr
        }
    }
    # PTR külön is: ha az A-rekord korábban (pl. a fordított zóna előtt) jött létre, a PTR hiányozhat
    $Utolso = $Rekordok[$nev].Split('.')[-1]
    if ($nev -ne 'intranet' -and -not (Get-DnsServerResourceRecord -ZoneName '100.1.10.in-addr.arpa' -Name $Utolso -ErrorAction SilentlyContinue)) {
        Add-DnsServerResourceRecordPtr -ZoneName '100.1.10.in-addr.arpa' -Name $Utolso -PtrDomainName "$nev.$Domain"
    }
}
# DC01 PTR-rekordja (a DC A-rekordját az AD magától létrehozza)
Get-DnsServerResourceRecord -ZoneName '100.1.10.in-addr.arpa' -Name '10' -RRType Ptr -ErrorAction SilentlyContinue |
    Where-Object { $_.RecordData.PtrDomainName -ne "dc01.$Domain." } |
    Remove-DnsServerResourceRecord -ZoneName '100.1.10.in-addr.arpa' -Force     # pl. régi intranet PTR
if (-not (Get-DnsServerResourceRecord -ZoneName '100.1.10.in-addr.arpa' -Name '10' -ErrorAction SilentlyContinue)) {
    Add-DnsServerResourceRecordPtr -ZoneName '100.1.10.in-addr.arpa' -Name '10' -PtrDomainName "dc01.$Domain"
}
# Továbbító: a nem saját neveket a nyilvános DNS oldja fel (internet a 2. NAT kártyán át).
# A tartományvezérlő-telepítés a telepítéskori NAT DNS-t (pl. 10.0.2.3) veszi fel továbbítónak, ami
# NAT-hálózat esetén nem válaszol, ezért a listát pontosan a kívánt értékre állítjuk (mint a BIND9-ben).
$Tovabbitok = @('8.8.8.8', '1.1.1.1')
$Jelenlegi  = @((Get-DnsServerForwarder).IPAddress | ForEach-Object { $_.IPAddressToString })
if (Compare-Object $Jelenlegi $Tovabbitok) {
    Set-DnsServerForwarder -IPAddress $Tovabbitok -PassThru | Out-Null
    Write-Host "DNS-továbbítók: $($Tovabbitok -join ', ')" -ForegroundColor Green
}
# Feltételes továbbító: a nordtech.hu zónát a Linux szerver (BIND9) kezeli, a tartományi kliensek
# is onnan kapják (különben a www.nordtech.hu a valódi internetes címre oldódna fel).
if (-not (Get-DnsServerZone -Name 'nordtech.hu' -ErrorAction SilentlyContinue)) {
    Add-DnsServerConditionalForwarderZone -Name 'nordtech.hu' -MasterServers '10.1.100.20' -ReplicationScope Forest
}
# A 2. (NAT, csak internet) kártya címe NE kerüljön a DNS-be: különben a nordtech.local és a dc01
# név a NAT-os 10.0.x.x címre is feloldódik, és a kliensek azon próbálják elérni a tartományvezérlőt.
# A NAT-kártya a saját NAT-feloldóját kérdezi (a 127.0.0.1-et a DNS-szerver nem figyeli, a belső címet
# pedig a NAT-kártyáról nem éri el), különben a Windows „nincs internet”-et jelez. A belső kártya az
# elsődleges, és nem visz alapértelmezett utat (a 10.1.100.1 csak a Packet Tracerben létezik).
Get-NetAdapter | Where-Object Name -ne $InterfaceAlias | ForEach-Object {
    Set-DnsClient -InterfaceAlias $_.Name -RegisterThisConnectionsAddress $false
    Set-DnsClientServerAddress -InterfaceAlias $_.Name -ResetServerAddresses
    Set-NetIPInterface -InterfaceAlias $_.Name -AddressFamily IPv4 -InterfaceMetric 50
}
Set-NetIPInterface -InterfaceAlias $InterfaceAlias -AddressFamily IPv4 -InterfaceMetric 10 -IgnoreDefaultRoutes Enabled
$DnsBeall = Get-DnsServerSetting -All               # a DNS-szerver csak a belső címen figyeljen
$DnsBeall.ListeningIPAddress = @($IP)
Set-DnsServerSetting -InputObject $DnsBeall
# A DNS-szerver induláskor a saját A-rekordját minden címére újra beírja (a NAT-os címre is);
# a PublishAddresses ezt a belső címre korlátozza (újraindítás után is érvényes).
$DnsParam = 'HKLM:\SYSTEM\CurrentControlSet\Services\DNS\Parameters'
if ((Get-ItemProperty $DnsParam -ErrorAction SilentlyContinue).PublishAddresses -ne $IP) {
    Set-ItemProperty -Path $DnsParam -Name PublishAddresses -Value $IP -Type String
    Restart-Service DNS
    Start-Sleep -Seconds 5
}
foreach ($nev in @('@', 'dc01', 'DomainDnsZones', 'ForestDnsZones')) {
    # FIGYELEM: a -Name '@' a zóna ÖSSZES rekordját visszaadja, ezért HostName-re is szűrünk
    # (enélkül az lnx01/lnxcl01 A-rekordokat is törölte).
    Get-DnsServerResourceRecord -ZoneName $Domain -Name $nev -RRType A -ErrorAction SilentlyContinue |
        Where-Object { $_.HostName -eq $nev -and $_.RecordData.IPv4Address.IPAddressToString -ne $IP } |
        Remove-DnsServerResourceRecord -ZoneName $Domain -Force
}

# --- Szervezeti egységek (OU) ---
function New-OUHaNincs([string]$Nev, [string]$Szulo) {
    if (-not (Get-ADOrganizationalUnit -Filter "Name -eq '$Nev'" -SearchBase $Szulo -SearchScope OneLevel)) {
        New-ADOrganizationalUnit -Name $Nev -Path $Szulo -ProtectedFromAccidentalDeletion $false
        Write-Host "OU létrehozva: $Nev" -ForegroundColor Green
    }
}
New-OUHaNincs 'NordTech' $DomainDN
$Gyoker = "OU=NordTech,$DomainDN"
New-OUHaNincs 'Csoportok'    $Gyoker      # biztonsági csoportok
New-OUHaNincs 'Szamitogepek' $Gyoker      # ide kerül a CL01 (GPO szoftvertelepítés célja)

# --- Felhasználók a users.csv-ből ---
$Felhasznalok = Import-Csv -Path $CsvUt -Encoding UTF8
foreach ($f in $Felhasznalok) {
    # Osztály OU (Iroda / Penzugy / Gyartas)
    New-OUHaNincs $f.osztaly $Gyoker
    $OU = "OU=$($f.osztaly),$Gyoker"

    # Osztály biztonsági csoportja (G_Iroda / G_Penzugy / G_Gyartas)
    if (-not (Get-ADGroup -Filter "Name -eq '$($f.csoport)'")) {
        New-ADGroup -Name $f.csoport -GroupScope Global -GroupCategory Security -Path "OU=Csoportok,$Gyoker"
        Write-Host "Csoport létrehozva: $($f.csoport)" -ForegroundColor Green
    }

    # Felhasználó
    if (-not (Get-ADUser -Filter "SamAccountName -eq '$($f.felhasznalo)'")) {
        New-ADUser `
            -SamAccountName    $f.felhasznalo `
            -UserPrincipalName "$($f.felhasznalo)@$Domain" `
            -Name              "$($f.vezeteknev) $($f.keresztnev)" `
            -Surname           $f.vezeteknev `
            -GivenName         $f.keresztnev `
            -Department        $f.osztaly `
            -Path              $OU `
            -AccountPassword   (ConvertTo-SecureString $f.jelszo -AsPlainText -Force) `
            -ChangePasswordAtLogon $false `
            -Enabled           $true
        Write-Host "Felhasználó létrehozva: $($f.felhasznalo)" -ForegroundColor Green
    }
    if ((Get-ADGroupMember -Identity $f.csoport).SamAccountName -notcontains $f.felhasznalo) {
        Add-ADGroupMember -Identity $f.csoport -Members $f.felhasznalo
    }
}

Write-Host 'Kész: AD DS + DNS beállítva. Ellenőrzés: Get-ADUser -Filter * -SearchBase "OU=NordTech,DC=nordtech,DC=local"' -ForegroundColor Cyan
