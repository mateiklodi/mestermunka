<#
  03_iis.ps1 – IIS webszerver HTTPS-sel (önaláírt tanúsítvány) a DC01-en
  NordTech Kft. vizsgaremek – Windows Server 2022

  Eredmény: https://intranet.nordtech.local (és http://) a NordTech intranet kezdőlapját adja.
  Az "intranet" DNS-rekordot a 01_ad.ps1 hozta létre (-> 10.1.100.10).
#>

$ErrorActionPreference = 'Stop'

$Oldal  = 'Default Web Site'
$Nevek  = @('intranet.nordtech.local', 'dc01.nordtech.local')
$WebMappa = 'C:\inetpub\wwwroot'

# 1. IIS szerepkör + kezelőeszközök (a telepítő a tűzfalon a 80/443 portot is megnyitja)
Install-WindowsFeature Web-Server -IncludeManagementTools | Out-Null
Import-Module WebAdministration

# 2. Önaláírt tanúsítvány a gép tanúsítványtárolójába (2 évig érvényes)
$Tanusitvany = Get-ChildItem Cert:\LocalMachine\My |
    Where-Object { $_.Subject -eq "CN=$($Nevek[0])" } | Select-Object -First 1
if (-not $Tanusitvany) {
    $Tanusitvany = New-SelfSignedCertificate -DnsName $Nevek -CertStoreLocation 'Cert:\LocalMachine\My' `
        -NotAfter (Get-Date).AddYears(2) -FriendlyName 'NordTech intranet'
}

# 3. HTTPS kötés (443-as port) a tanúsítvánnyal
if (-not (Get-WebBinding -Name $Oldal -Protocol https)) {
    New-WebBinding -Name $Oldal -Protocol https -Port 443 -IPAddress '*'
}
if (-not (Test-Path 'IIS:\SslBindings\0.0.0.0!443')) {   # újrafuttatáskor ne dobjon hibát
    (Get-WebBinding -Name $Oldal -Protocol https).AddSslCertificate($Tanusitvany.Thumbprint, 'My')
}

# 4. Egyszerű kezdőlap (UTF-8)
$Html = @'
<!DOCTYPE html>
<html lang="hu">
<head><meta charset="utf-8"><title>NordTech Kft. – Intranet</title></head>
<body style="font-family:Segoe UI,Arial">
  <h1>NordTech Kft. – Intranet</h1>
  <p>Kiszolgáló: DC01 (Windows Server 2022, IIS) – 10.1.100.10</p>
  <p>Telephelyek: Budapest (központ), Győr (gyár), Debrecen (iroda)</p>
</body>
</html>
'@
Set-Content -Path (Join-Path $WebMappa 'index.html') -Value $Html -Encoding UTF8

Write-Host "Kész: https://$($Nevek[0]) (tanúsítvány ujjlenyomata: $($Tanusitvany.Thumbprint))" -ForegroundColor Cyan
Write-Host 'Ellenőrzés kliensről: böngészőben https://intranet.nordtech.local (önaláírt -> biztonsági figyelmeztetés várható)' -ForegroundColor Cyan
