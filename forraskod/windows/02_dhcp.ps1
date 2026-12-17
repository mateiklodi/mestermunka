<#
  02_dhcp.ps1 – DHCP-kiszolgáló a DC01-en
  NordTech Kft. vizsgaremek – Windows Server 2022

  Hatókör: 10.1.100.100 – 10.1.100.179 (NT-LAN).
  A Linux szerver (Kea) a .180 – .199 tartományt osztja: a két tartomány nem fedi egymást
  (split-scope), így mindkét DHCP-szerver futhat egyszerre ugyanabban a hálózatban.
  Előfeltétel: 01_ad.ps1 kész (a DHCP-t az AD-ben engedélyezni kell).
#>

$ErrorActionPreference = 'Stop'

$Domain   = 'nordtech.local'
$DcFqdn   = 'dc01.nordtech.local'
$DcIP     = '10.1.100.10'
$ScopeId  = '10.1.100.0'
$Kezdo    = '10.1.100.100'
$Veg      = '10.1.100.179'
$Maszk    = '255.255.255.0'
$Atjaro   = '10.1.100.1'
$DnsSzerv = @('10.1.100.10', '10.1.100.20')   # DC01 + LNX01

# 1. Szerepkör telepítése
Install-WindowsFeature DHCP -IncludeManagementTools | Out-Null

# 2. Helyi DHCP biztonsági csoportok (DHCP Administrators / Users) létrehozása
netsh dhcp add securitygroups | Out-Null
Restart-Service DHCPServer

# 3. Engedélyezés az Active Directoryban (enélkül a tartományban nem oszt címet)
if (-not (Get-DhcpServerInDC | Where-Object IPAddress -eq $DcIP)) {
    Add-DhcpServerInDC -DnsName $DcFqdn -IPAddress $DcIP
}

# 4. Hatókör (scope)
if (-not (Get-DhcpServerv4Scope -ScopeId $ScopeId -ErrorAction SilentlyContinue)) {
    Add-DhcpServerv4Scope -Name 'NT-LAN' -StartRange $Kezdo -EndRange $Veg -SubnetMask $Maszk `
        -LeaseDuration (New-TimeSpan -Days 8) -State Active
}

# 5. Opciók: alapértelmezett átjáró (003), DNS-szerverek (006), DNS-tartomány (015)
#    -Force: ne ellenőrizze, hogy az LNX01 DNS-szerver már fut-e
Set-DhcpServerv4OptionValue -ScopeId $ScopeId -Router $Atjaro -DnsServer $DnsSzerv -DnsDomain $Domain -Force

# 6. A Kiszolgálókezelő "konfigurálás befejezése" figyelmeztetésének eltüntetése
Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\ServerManager\Roles\12' -Name ConfigurationState -Value 2

Write-Host "Kész: DHCP hatókör $Kezdo - $Veg aktív. Ellenőrzés: Get-DhcpServerv4Scope; Get-DhcpServerv4Lease -ScopeId $ScopeId" -ForegroundColor Cyan
