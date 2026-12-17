<#
  02_tesztek.ps1 – A NordTech prototípus T101–T108 tesztjei mindkét oldalon, a gazdagépről, ítélettel
  NordTech Kft. vizsgaremek – Windows gazdagép, VirtualBox 7.x; a 01_telepites_indito.ps1 után futtatandó.

    powershell -ExecutionPolicy Bypass -File forraskod\virtualbox\02_tesztek.ps1

  Windows-oldal: VBoxManage guestcontrol a DC01-en és a CL01-en (tartományi felhasználókkal is).
  Linux-oldal : a forraskod\linux\teszt_T101-T108.sh az LNX01-en (SSH a NAT-porttovábbításon át),
                a kliensoldali ellenőrzéseket az LNXCL01-en végzi.
  Kimenet: <NaploMappa>\vegleges<Utotag>_windows_T101-T108.txt és ..._linux_T101-T108.txt, a fejlécben
  időbélyeg és a forraskod mappa SHA256-összesítője (a tesztelt szkriptverzió azonosítója).
  Minden ellenőrzés PASS/FAIL sort ad; ha bármelyik FAIL, a kilépési kód 1.
  Előtte előfeltétel-ellenőrzés (VM fut, életjel, guestcontrol, SSH, szolgáltatások): ha nem teljesül, KORNYEZETI HIBA, kód 2.
#>
param(
    [string]$Cel         = '',   # alap: <a projekt gyökérmappájának meghajtója>\VMs
    [string]$Utotag      = '',
    [int]   $SshPort     = 2223,
    [string]$WinJelszo   = 'Jelszo1',
    [string]$FelhJelszo  = 'Nordtech2026!',
    [string]$LinuxFelh   = 'rendszergazda',
    [string]$LinuxJelszo = 'Ab12345!',
    [string]$NaploMappa  = '',  # alap: <szülő>\teszt_kimenetek
    [ValidateSet('Mind', 'Windows', 'Linux', 'Kereszt')]
    [string]$Oldal       = 'Mind'   # Kicsi profil: páronként fut (Windows: DC01+CL01, Linux: LNX01+LNXCL01, Kereszt: DC01+LNX01)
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
if (-not $Cel) { $Cel = Join-Path (Split-Path $Gyoker -Qualifier) 'VMs' }
if (-not $NaploMappa) { $NaploMappa = Join-Path $Szulo 'teszt_kimenetek' }
$VB = Find-VBoxManage
if (-not $VB) { Write-Host 'HIBA: nem található a VBoxManage.exe – telepítsd a VirtualBox 7.x-et (https://www.virtualbox.org).' -ForegroundColor Red; exit 2 }
[Console]::OutputEncoding = New-Object Text.UTF8Encoding $false
$Tmp    = Join-Path $Cel 'tmp'; New-Item -ItemType Directory -Force $Tmp, $NaploMappa | Out-Null
$env:TEMP = $Tmp; $env:TMP = $Tmp
$Kulcs  = Join-Path $Cel 'labkey\nordtech_lab'
$DC = "DC01$Utotag"; $CL = "CL01$Utotag"; $LX = "LNX01$Utotag"
$Elotag = if ($Utotag) { "vegleges$Utotag" } else { 'vegleges' }
# a korábbi kimenet nem vész el: a futás elején időbélyeges névre kerül (a FAIL-es is)
$Oldalak = switch ($Oldal) { 'Windows' { 'windows' } 'Linux' { 'linux' } 'Kereszt' { 'kereszt' } default { 'windows', 'linux' } }   # csak a most futó oldal korábbi kimenete
Get-ChildItem $NaploMappa -Filter "$Elotag`_*_T101-T108.txt" -ErrorAction SilentlyContinue | Where-Object { $Oldalak -contains ($_.Name -split '_')[1] } | ForEach-Object {
    Rename-Item $_.FullName ($_.BaseName + '_' + $_.LastWriteTime.ToString('yyyyMMdd_HHmm') + '.txt') }

# A tesztelt szkriptverzió azonosítója: a forraskod mappa összes fájljának SHA256-összesítője
$Fajlok = Get-ChildItem (Join-Path $Gyoker 'forraskod') -Recurse -File | Sort-Object FullName
$Osszesito = ($Fajlok | ForEach-Object { (Get-FileHash $_.FullName -Algorithm SHA256).Hash + '  ' + $_.FullName.Substring($Gyoker.Length + 1) }) -join "`n"
$Verzio = (Get-FileHash -InputStream ([IO.MemoryStream]::new([Text.Encoding]::UTF8.GetBytes($Osszesito))) -Algorithm SHA256).Hash.Substring(0, 16)
$Fej = "NordTech T101–T108 – $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') – VM-ek: $DC $CL $LX LNXCL01$Utotag – forraskod SHA256: $Verzio ($($Fajlok.Count) fájl)"

# ---------------- Windows: PowerShell-kód futtatása a vendégen, a kimenet végén NT_RC=<kód> ----------------
# A gazdagépi VBoxManage 7.1.6 a 'guestcontrol run' végén összeomolhat (VirtualBox bug #22175), ilyenkor a kimenet elvész.
# Ezért a vendégszkript GUID-os jelölőfájlba ír KEZDET, majd kimenet + NT_RC + VEGE sort (UTF-8: az ékezetek is helyesek);
# a fájlt copyfrom-mal olvassuk (3× ismételve). Rc=-1: el sem indult (újrapróbálható); Rc=-2: elindult, de nem fejeződött be
# (NEM futtatjuk újra, mert a teszt nyomot hagy, pl. T105/T106 fájl).
# Kemény időkorlátos VBoxManage-hívás: befagyott vendégnél a guestcontrol saját --timeout-ja nem érvényesül, a hívás
# korlát nélkül blokkolt (mért: 2026-12-13, CL01-KICSI, 19 perc csend). Lejáratkor a folyamatot leállítjuk, naplózunk, kód 124.
function Invoke-VBoxIdo([int]$Mp, [string[]]$A) {
    $si = New-Object Diagnostics.ProcessStartInfo $VB
    $si.Arguments = ($A | ForEach-Object { if ($_ -eq '' -or $_ -match '[\s"]') { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' } else { $_ } }) -join ' '
    $si.UseShellExecute = $false; $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true; $si.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($si); $o = $p.StandardOutput.ReadToEndAsync(); $h = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($Mp * 1000)) {
        try { $p.Kill() } catch { }   # szándékos: közben kiléphetett
        Write-Host "IDŐKORLÁT: VBoxManage $($A[0..2] -join ' ') $Mp s alatt sem tért vissza – leállítva (befagyott vendég?)"
        $global:LASTEXITCODE = 124; return "IDŐKORLÁT ($Mp s): VBoxManage $($A[0..2] -join ' ')"
    }
    $p.WaitForExit(); $global:LASTEXITCODE = $p.ExitCode; return ($o.Result + $h.Result)
}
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
function Invoke-Win1([string]$Vm, [string]$Felh, [string]$Jelszo, [string]$Kod, [int]$Mp = 300) {
    $id = [guid]::NewGuid().ToString('N'); $f = Join-Path $Tmp "t_$id.ps1"; $vki = "C:\Users\Public\t_$id.out"
    $teljes = "`$ErrorActionPreference='Stop'; `$ProgressPreference='SilentlyContinue'`r`n" +
        "`$NT_u = New-Object Text.UTF8Encoding `$false; [IO.File]::WriteAllText('$vki', `"KEZDET $id`r`n`", `$NT_u)`r`n" +
        "`$NT_l = New-Object System.Collections.Generic.List[string]; `$NT_rc = 0`r`n" +
        "try { & {`r`n$Kod`r`n} | Out-String -Stream | ForEach-Object { `$NT_l.Add(`$_); `$_ } } catch { `$NT_l.Add('HIBA: ' + `$_); 'HIBA: ' + `$_; `$NT_rc = 1 }`r`n" +
        "`$NT_l.Add(`"NT_RC=`$NT_rc`"); `$NT_l.Add(`"VEGE $id`"); [IO.File]::AppendAllText('$vki', ((`$NT_l -join `"`r`n`") + `"`r`n`"), `$NT_u); `"NT_RC=`$NT_rc`""
    [IO.File]::WriteAllText($f, $teljes, (New-Object Text.UTF8Encoding $true))
    $cel = 'C:\Users\Public\' + (Split-Path $f -Leaf)
    $a = @('--username', $Felh, '--password', $Jelszo, '--domain', 'nordtech')
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        $k1 = Invoke-VBoxIdo 120 (@('guestcontrol', $Vm, 'copyto') + $a + @('--target-directory', 'C:\Users\Public\', $f))
        if ($LASTEXITCODE -ne 0) { return [pscustomobject]@{ Rc = -1; Ki = "copyto hiba: $k1" } }
        $ki = Invoke-VBoxIdo ($Mp + 120) (@('guestcontrol', $Vm, 'run') + $a + @('--timeout', "$($Mp * 1000)", '--wait-stdout', '--wait-stderr',
            '--exe', 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe', '--', 'powershell.exe', '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $cel))
        $gk = $LASTEXITCODE
        $t = Read-WinJelolo $Vm $a $vki $id; $h = (Get-Date).AddSeconds($Mp)
        while ($t -and $t -notmatch "VEGE $id" -and (Get-Date) -lt $h) { Start-Sleep -Seconds 5; $t = Read-WinJelolo $Vm $a $vki $id }
        [void](Invoke-VBoxIdo 120 (@('guestcontrol', $Vm, 'rm') + $a + @($cel, $vki)))
    } finally { $ErrorActionPreference = $e; Remove-Item $f -ErrorAction SilentlyContinue }   # szándékos: takarítás
    if ($t -match "VEGE $id" -and $t -match 'NT_RC=(\d+)') {
        $rc = [int]$Matches[1]; return [pscustomobject]@{ Rc = $rc; Ki = (($t -split "`r?`n" | Where-Object { $_ -notmatch "^(KEZDET|VEGE) $id$" }) -join "`r`n") } }
    if ($t) { return [pscustomobject]@{ Rc = -2; Ki = "elindult, de $Mp s alatt nem fejeződött be: $($t.Trim())" } }
    return [pscustomobject]@{ Rc = -1; Ki = "a parancs nem indult el (guestcontrol kód: $gk): $($ki.Trim())" }
}
# Egy tartományi felhasználó első belépésekor a profil létrehozása tovább tart, mint a vendég-munkamenet 30 s-os
# indítási ideje ("Error starting guest session", VERR_DUPLICATE): a munkamenet-hibát (Rc=-1) legfeljebb 4-szer újrapróbáljuk
function Invoke-Win([string]$Vm, [string]$Felh, [string]$Jelszo, [string]$Kod, [int]$Mp = 300) {
    for ($i = 1; $i -le 4; $i++) {
        $r = Invoke-Win1 $Vm $Felh $Jelszo $Kod $Mp
        if ($r.Rc -ne -1) { return $r }
        Write-Host "    ($Vm, ${Felh}: vendég-munkamenet hiba, $i. próba – újra 20 s múlva)"; Start-Sleep -Seconds 20
    }
    # 4 próba után sem indult el a parancs a vendégen: nem tesztkudarc, hanem elérhetetlen gép (K17 19:24: befagyott DC01,
    # 10 percnyi Rc=-1 FAIL) -> egyetlen hangos sor és azonnali leállás
    $s = "ELŐFELTÉTEL-HIBA: $Vm nem érhető el (Rc=-1, 4 próba) – a gép valószínűleg befagyott; teendő: a gép kikapcsolása (VBoxManage controlvm $Vm poweroff), majd az indító újrafuttatása"
    Write-Host $s
    [IO.File]::WriteAllLines((Join-Path $NaploMappa "$Elotag`_ELOFELTETEL_HIBA.txt"), [string[]]@($Fej, $s), (New-Object Text.UTF8Encoding $true))
    exit 2
}
$WinKi = New-Object System.Collections.ArrayList; $WinHiba = 0
# Kicsi profil (páronkénti futás): a másik oldal szerverét kérő ellenőrzések nem buknak és nem PASS-ok, hanem
# ATHELYEZVE sort kapnak; a kereszt-fázis (-Oldal Kereszt, a két szerver fut) PASS/FAIL sorai pótolják őket
$Paros = ($Oldal -eq 'Windows' -or $Oldal -eq 'Linux')
function Add-Athelyezve([string]$Id, [string]$Leiras) { $s = "ATHELYEZVE  $Id $Leiras – a kereszt-fázisban ellenőrizve (a szerverekről)"; [void]$WinKi.Add($s); Write-Host $s }
function Test-Win([string]$Id, [string]$Leiras, [string]$Vm, [string]$Felh, [string]$Jelszo, [string]$Kod) {
    $r = Invoke-Win $Vm $Felh $Jelszo $Kod
    $tiszta = ($r.Ki -split "`r?`n" | Where-Object { $_ -notmatch '^NT_RC=' -and $_.Trim() }) | ForEach-Object { "    $_" }
    [void]$WinKi.Add("[$Vm, NORDTECH\$Felh] $Leiras"); $tiszta | ForEach-Object { [void]$WinKi.Add($_) }
    if ($r.Rc -eq 0) { [void]$WinKi.Add("PASS  $Id $Leiras") } else { [void]$WinKi.Add("FAIL  $Id $Leiras (Rc=$($r.Rc))"); $script:WinHiba++ }
    Write-Host ("{0}  {1} {2}" -f $(if ($r.Rc -eq 0) { 'PASS' } else { 'FAIL' }), $Id, $Leiras)
}
$A = 'Rendszergazda'
[void]$WinKi.Add($Fej)

# ---------------- Előfeltételek: ha a környezet nem kész, nem FAIL-sorozat, hanem egyetlen KORNYEZETI HIBA ----------------
$Ssh = @('-i', $Kulcs, '-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no', '-o', "UserKnownHostsFile=$(Join-Path (Split-Path $Kulcs) 'known_hosts')", '-o', 'ConnectTimeout=10', '-o', 'LogLevel=ERROR')
$Hiany = @()
$Futo = (& $VB list runningvms) -join ' '
$Kell = switch ($Oldal) { 'Windows' { $DC, $CL } 'Linux' { $LX, "LNXCL01$Utotag" } 'Kereszt' { $DC, $LX } default { $DC, $CL, $LX, "LNXCL01$Utotag" } }
foreach ($v in $Kell) {
    if ($Futo -notmatch "`"$v`"") { $Hiany += "$v nem fut"; continue }
    $cfg = (& $VB showvminfo $v --machinereadable | Select-String '^CfgFile="(.+)"').Matches[0].Groups[1].Value -replace '\\\\', '\'
    $lf = Join-Path (Split-Path $cfg) 'Logs\VBox.log'; if (-not (Test-Path $lf)) { Write-Host "FIGYELMEZTETÉS: $v VBox.log nem olvasható ($lf) – befagyás-ellenőrzés kihagyva" }
    $u = Select-String -Path $lf -Pattern 'Guest seems to be unresponsive|Guest is alive' -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($u -and $u.Line -match 'unresponsive') { $Hiany += "$v életjele kiesett (BEFAGYAS gyanú): $($u.Line.Trim())" }
}
if (-not $Hiany) {
    foreach ($v in @($DC, $CL) | Where-Object { $Kell -contains $_ }) { if ((Invoke-Win $v $A $WinJelszo "'el'" 60).Rc -ne 0) { $Hiany += "$v guestcontrol nem válaszol" } }
    if ($Kell -contains $LX) {
    $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & ssh @Ssh -p $SshPort "$LinuxFelh@127.0.0.1" ('systemctl is-active slapd kea-dhcp4-server named apache2 smbd cups >/dev/null' + $(if ($Kell -contains "LNXCL01$Utotag") { ' && ssh -o BatchMode=yes -o ConnectTimeout=10 10.1.100.30 true' })) 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { $Hiany += "LNX01 SSH / szolgáltatások / LNXCL01 elérése sikertelen (kód $LASTEXITCODE)" }
    $ErrorActionPreference = $e
    }
}
if ($Hiany) {
    $Hiany | ForEach-Object { Write-Host "KORNYEZETI HIBA: $_" }
    [IO.File]::WriteAllLines((Join-Path $NaploMappa "$Elotag`_KORNYEZETI_HIBA.txt"), [string[]](@($Fej) + ($Hiany | ForEach-Object { "KORNYEZETI HIBA: $_" })), (New-Object Text.UTF8Encoding $true))
    exit 2
}
Write-Host "Előfeltételek rendben ($Oldal): a VM-ek futnak, életjel OK, guestcontrol és SSH válaszol."
if ($Oldal -eq 'Mind' -or $Oldal -eq 'Windows') {


Test-Win 'T101' 'legalább 6 AD-felhasználó a NordTech OU-ban, csoporttagság' $DC $A $WinJelszo @'
$u = @(Get-ADUser -Filter * -SearchBase 'OU=NordTech,DC=nordtech,DC=local'); "felhasználók: $($u.Count)"
if ($u.Count -lt 6) { throw 'kevesebb mint 6 felhasználó' }
$t = (Get-ADGroupMember G_Iroda).SamAccountName; "G_Iroda: $($t -join ', ')"; if ($t -notcontains 'kovacs.anna') { throw 'kovacs.anna nem tagja a G_Irodának' }
'@
Test-Win 'T101' 'tartományi belépés a CL01-en (kovacs.anna)' $CL 'kovacs.anna' $FelhJelszo @'
$w = whoami; $w; if ($w -ne 'nordtech\kovacs.anna') { throw "whoami: $w" }
$cs = Get-CimInstance Win32_ComputerSystem; "$($cs.Name) – $($cs.Domain)"; if ($cs.Domain -ne 'nordtech.local') { throw 'nem tartományi tag' }
'@
Test-Win 'T102' 'a CL01 DHCP-címe (split-scope: DC01 .100–.179 vagy LNX01/Kea .180–.199)' $CL $A $WinJelszo @'
# Split-scope: mindkét kiszolgáló ajánl, a kliens az elsőként érkezőt fogadja el; mindkét eset helyes, ha a cím a kiosztó saját tartományából való
$c = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=true' | Where-Object { $_.IPAddress -match '^10\.1\.100\.' }
$ip = $c.IPAddress | Where-Object { $_ -match '^10\.1\.100\.' } | Select-Object -First 1; $n = [int]($ip -split '\.')[3]
"IP: $ip  DHCP: $($c.DHCPEnabled)  DHCP-szerver: $($c.DHCPServer)"
if (-not $c.DHCPEnabled) { throw 'nem DHCP-s' }
$jo = ($c.DHCPServer -eq '10.1.100.10' -and $n -ge 100 -and $n -le 179) -or ($c.DHCPServer -eq '10.1.100.20' -and $n -ge 180 -and $n -le 199)
if (-not $jo) { throw 'a cím nem a kiosztó kiszolgáló tartományából való' }
'@
Test-Win 'T102' 'DHCP-hatókör a DC01-en (aktív, .100–.179)' $DC $A $WinJelszo @'
$s = Get-DhcpServerv4Scope -ScopeId 10.1.100.0; "$($s.StartRange) – $($s.EndRange) $($s.State)"
if ($s.State -ne 'Active' -or "$($s.StartRange)" -ne '10.1.100.100' -or "$($s.EndRange)" -ne '10.1.100.179') { throw 'hatókör eltér' }
'@
Test-Win 'T103' "DNS-feloldás a CL01-ről (AD-zóna, $(if (-not $Paros) { 'nordtech.hu, ' })PTR, külső név)" $CL $A $WinJelszo (("`$Paros = `$$Paros`r`n") + @'
$v = [ordered]@{ 'intranet.nordtech.local' = '10.1.100.10'; 'dc01.nordtech.local' = '10.1.100.10'; 'lnx01.nordtech.local' = '10.1.100.20' }
if (-not $Paros) { $v['www.nordtech.hu'] = '10.1.100.20' }    # a feltételes továbbító az LNX01 BIND-jére mutat
foreach ($n in $v.Keys) { $ip = (Resolve-DnsName $n -Type A -DnsOnly -NoHostsFile | Where-Object Type -eq A).IPAddress; "$n -> $($ip -join ',')"; if ($ip -notcontains $v[$n]) { throw "$n hibás" } }
$p = (Resolve-DnsName 10.1.100.20 -DnsOnly).NameHost; "10.1.100.20 -> $p"; if (-not $p) { throw 'nincs PTR' }
$g = (Resolve-DnsName www.google.com -Type A -DnsOnly | Where-Object Type -eq A).IPAddress; "www.google.com -> $($g[0])"; if (-not $g) { throw 'külső név nem oldódik fel' }
'@)
if ($Paros) { Add-Athelyezve 'T103' 'www.nordtech.hu feloldása a DC01 feltételes továbbítóján át (az LNX01 BIND-je kell hozzá)' }
Test-Win 'T104' "HTTP/HTTPS a CL01-ről (IIS intranet$(if (-not $Paros) { ', Apache www' }))" $CL $A $WinJelszo (("`$Paros = `$$Paros`r`n") + @'
# curl.exe (Windows 10 része): az önaláírt labor-tanúsítvány miatt -k; a .NET TLS-kliense helyett, amely a régi LTSC-n bontja a kapcsolatot
$cimek = @('http://intranet.nordtech.local/', 'https://intranet.nordtech.local/'); if (-not $Paros) { $cimek += 'https://www.nordtech.hu/' }
foreach ($u in $cimek) {
    $k = curl.exe -s -k -o NUL -w '%{http_code}' --max-time 30 $u; "$u -> $k"; if ($k -ne '200') { throw "$u nem 200" } }
if (-not $Paros) {
$k = curl.exe -s -o NUL -w '%{http_code} %{redirect_url}' --max-time 30 http://www.nordtech.hu/; "http://www.nordtech.hu/ -> $k"; if ($k -notmatch '^301 https://') { throw 'nincs 301 átirányítás https-re' } }
'@)
if ($Paros) { Add-Athelyezve 'T104' 'https://www.nordtech.hu/ 200 és http -> 301 (az LNX01 Apache-ja kell hozzá)' }
$Jel = "T105-$(Get-Date -Format yyyyMMdd-HHmmss)"     # futásonként egyedi fájlnév és tartalom
Test-Win 'T105' 'szabo.eva (Pénzügy) ír a Penzugy és Kozos megosztásba, visszaolvasással' $CL 'szabo.eva' $FelhJelszo ("`$Jel = '$Jel'`n" + @'
foreach ($m in 'Penzugy', 'Kozos') {
    $f = "\\DC01\$m\$Jel`_szabo.eva.txt"; "$Jel $m" | Out-File $f -ErrorAction Stop
    $v = (Get-Content $f -ErrorAction Stop | Select-Object -First 1).Trim(); "$f -> '$v'"; if ($v -ne "$Jel $m") { throw "$m visszaolvasás eltér" } }
'@)
Test-Win 'T105' 'kovacs.anna (Iroda) a Penzugy-be nem ír, a Kozos-ba igen' $CL 'kovacs.anna' $FelhJelszo ("`$Jel = '$Jel'`n" + @'
$tiltva = $false
try { "x" | Out-File "\\DC01\Penzugy\$Jel`_kovacs.anna.txt" -ErrorAction Stop } catch { $tiltva = $true; "Penzugy (várt hiba): $($_.Exception.Message)" }
if (-not $tiltva) { throw 'kovacs.anna írhatott a Penzugy megosztásba' }
$f = "\\DC01\Kozos\$Jel`_kovacs.anna.txt"; "$Jel Kozos" | Out-File $f -ErrorAction Stop
$v = (Get-Content $f -ErrorAction Stop | Select-Object -First 1).Trim(); "$f -> '$v'"; if ($v -ne "$Jel Kozos") { throw 'Kozos visszaolvasás eltér' }
'@)
$NyomtJel = "T106-$(Get-Date -Format yyyyMMdd-HHmmss)"   # egyedi jelölő a nyomtatott szövegben
Test-Win 'T106' 'nyomtatás az NT-Nyomtato-ra (port: \\DC01\NT-Nyomtato, kovacs.anna)' $CL 'kovacs.anna' $FelhJelszo ("`$NyomtJel = '$NyomtJel'`n" + @'
# a 07_cl01_join által létrehozott helyi NT-Nyomtato (port: \\DC01\NT-Nyomtato); a 32 bites kliens miatt nem Point and Print
$p = Get-Printer -Name NT-Nyomtato -ErrorAction Stop; "nyomtató: $($p.Name)  port: $($p.PortName)"
"NordTech $NyomtJel tesztoldal" | Out-Printer -Name NT-Nyomtato; "elküldve: $NyomtJel"
'@)
Start-Sleep -Seconds 15
Test-Win 'T106' 'a feladat kinyomtatva: a jelölő a DC01 .prn fájljában, 307-es esemény, üres sor' $DC $A $WinJelszo ("`$NyomtJel = '$NyomtJel'`n" + @'
$t = Get-Content C:\Nyomtatas\nt-nyomtato.prn -Raw; if ($t -notmatch [regex]::Escape($NyomtJel)) { throw "a .prn nem tartalmazza: $NyomtJel" }
".prn tartalmazza: $NyomtJel  ($((Get-Item C:\Nyomtatas\nt-nyomtato.prn).LastWriteTime))"
$e = Get-WinEvent -LogName Microsoft-Windows-PrintService/Operational -MaxEvents 30 | Where-Object { $_.Id -eq 307 -and $_.TimeCreated -gt (Get-Date).AddMinutes(-3) } | Select-Object -First 1
if (-not $e) { throw 'nincs friss 307-es esemény' }; "307: $($e.TimeCreated)"
$q = @(Get-PrintJob -PrinterName NT-Nyomtato).Count; "sorban: $q"; if ($q -ne 0) { throw 'a sor nem üres' }
'@)
Test-Win 'T107' 'Windows Server Backup: napi 21:00, cél a MENTES kötet' $DC $A $WinJelszo @'
$p = Get-WBPolicy; $ido = @(Get-WBSchedule -Policy $p | ForEach-Object { $_.ToString('HH:mm') }); $cel = @(Get-WBBackupTarget -Policy $p | ForEach-Object { $_.Label })
"ütemezés: $($ido -join ',')  cél: $($cel -join ',')  rendszerállapot: $($p.SystemState)"
if ($ido -notcontains '21:00') { throw 'az ütemezés nem 21:00' }   # a célt alább a kötet címkéje és típusa igazolja
$v = Get-Volume -DriveLetter E; "E: $($v.FileSystemLabel) $($v.DriveType) $([int]($v.Size/1GB)) GB"; if ($v.FileSystemLabel -ne 'MENTES' -or $v.DriveType -ne 'Fixed') { throw 'E: nem a MENTES helyi kötet' }
'@
Test-Win 'T108' 'Chrome a GPO-ból a CL01-en' $CL $A $WinJelszo @'
$c = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $c) { throw 'nincs chrome.exe' }; "chrome: $((Get-Item $c).VersionInfo.ProductVersion)"
$g = gpresult /scope computer /r | Select-String 'Chrome telepites'; "GPO: $g"; if (-not $g) { throw 'a Chrome telepites GPO nincs alkalmazva' }
'@
foreach ($v in $DC, $CL) {
    Test-Win 'T109' "Frissítési szabályzat: nincs automatikus Windows Update ($v, NoAutoUpdate = 1)" $v $A $WinJelszo @'
$e = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -ErrorAction SilentlyContinue).NoAutoUpdate
"NoAutoUpdate = $e"; if ($e -ne 1) { throw 'az automatikus frissítés nincs tiltva' }
'@
}
$WinAth = @($WinKi | Where-Object { $_ -like 'ATHELYEZVE*' }).Count; $AthSzov = if ($WinAth) { " (ATHELYEZVE a kereszt-fázisba: $WinAth)" } else { '' }
# 0 lefutott teszt nem siker (csendes hamis PASS ellen)
if (-not @($WinKi | Where-Object { $_ -like 'PASS*' }).Count) { [void]$WinKi.Add('FAIL  (nem futott le egy Windows-teszt sem)'); $script:WinHiba++ }
$WinOsszes = if ($WinHiba -eq 0) { "OSSZESITES: minden teszt PASS$AthSzov" } else { "OSSZESITES: $WinHiba FAIL$AthSzov" }
[void]$WinKi.Add(''); [void]$WinKi.Add($WinOsszes)
$WinFajl = Join-Path $NaploMappa "$Elotag`_windows_T101-T108.txt"
[IO.File]::WriteAllLines($WinFajl, [string[]]$WinKi, (New-Object Text.UTF8Encoding $true))
Write-Host "Windows: $WinOsszes -> $WinFajl"
}
if ($Oldal -eq 'Windows') { if ($WinHiba -eq 0) { Write-Host 'EREDMÉNY: minden teszt PASS (Windows-oldal)'; exit 0 }; Write-Host "EREDMÉNY: HIBA (Windows FAIL: $WinHiba)"; exit 1 }

# ---------------- Kereszt-fázis (Kicsi profil): csak a két szerver fut, a két oldal közti függések a szerverekről ----------------
if ($Oldal -eq 'Kereszt') {
    $KKi = New-Object System.Collections.ArrayList; [void]$KKi.Add($Fej); $KHiba = 0
    function Add-K([string]$Id, [string]$Leiras, [int]$Rc, [string]$Ki) {
        [void]$KKi.Add($Leiras); ($Ki -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch '^NT_RC=' }) | ForEach-Object { [void]$KKi.Add("    $_") }
        $s = if ($Rc -eq 0) { "PASS  $Id $Leiras" } else { $script:KHiba++; "FAIL  $Id $Leiras (Rc=$Rc)" }; [void]$KKi.Add($s); Write-Host $s
    }
    function Invoke-LxK([string]$Parancs) {
        $e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        $ki = & ssh @Ssh -p $SshPort "$LinuxFelh@127.0.0.1" $Parancs 2>&1 | ForEach-Object { "$_" } | Out-String; $rc = $LASTEXITCODE; $ErrorActionPreference = $e
        [pscustomobject]@{ Rc = $rc; Ki = $ki }
    }
    $r = Invoke-Win $DC $A $WinJelszo @'
$ip = (Resolve-DnsName www.nordtech.hu -Server 127.0.0.1 -Type A -DnsOnly | Where-Object Type -eq A).IPAddress; "www.nordtech.hu -> $($ip -join ',') (DC01 DNS, feltételes továbbító)"
if ($ip -notcontains '10.1.100.20') { throw 'a feltételes továbbító nem az LNX01-re mutat' }
'@
    Add-K 'T103' 'DC01: www.nordtech.hu feloldása a feltételes továbbítón át (-> LNX01 BIND)' $r.Rc $r.Ki
    $r = Invoke-Win $DC $A $WinJelszo @'
$k = curl.exe -s -k -o NUL -w '%{http_code}' --max-time 30 https://www.nordtech.hu/; "https://www.nordtech.hu/ -> $k"; if ($k -ne '200') { throw 'nem 200' }
$k = curl.exe -s -o NUL -w '%{http_code} %{redirect_url}' --max-time 30 http://www.nordtech.hu/; "http://www.nordtech.hu/ -> $k"; if ($k -notmatch '^301 https://') { throw 'nincs 301 átirányítás https-re' }
'@
    Add-K 'T104' 'DC01: https://www.nordtech.hu/ 200 és http -> 301 (LNX01 Apache)' $r.Rc $r.Ki
    $r = Invoke-LxK "dig +short @10.1.100.20 intranet.nordtech.local | tee /dev/stderr | grep -qx 10.1.100.10"
    Add-K 'T103' 'LNX01: intranet.nordtech.local -> 10.1.100.10 (BIND továbbítás a DC01-re)' $r.Rc $r.Ki
    $r = Invoke-LxK "curl -sk -o /dev/null -w '%{http_code}' --max-time 30 https://intranet.nordtech.local/ | tee /dev/stderr | grep -qx 200"
    Add-K 'T104' 'LNX01: https://intranet.nordtech.local/ 200 (DC01 IIS)' $r.Rc $r.Ki
    # split-scope: mindkét hatókör él, és a két tartomány nem fed át
    $w = Invoke-Win $DC $A $WinJelszo "`$s = Get-DhcpServerv4Scope -ScopeId 10.1.100.0; 'DC01=' + `$s.StartRange + '-' + `$s.EndRange + ' ' + `$s.State"
    $l = Invoke-LxK "systemctl is-active kea-dhcp4-server && grep -o '10\.1\.100\.[0-9]* - 10\.1\.100\.[0-9]*' /etc/kea/kea-dhcp4.conf"
    $ki = "$($w.Ki.Trim())`n$($l.Ki.Trim())"; $rc = 1
    if ($w.Rc -eq 0 -and $l.Rc -eq 0 -and $w.Ki -match 'DC01=10\.1\.100\.(\d+)-10\.1\.100\.(\d+) Active' ) {
        $d1 = [int]$Matches[1]; $d2 = [int]$Matches[2]
        if ($l.Ki -match '10\.1\.100\.(\d+) - 10\.1\.100\.(\d+)') { $k1 = [int]$Matches[1]; $k2 = [int]$Matches[2]
            $ki += "`nDC01 .$d1–.$d2, Kea .$k1–.$k2 – átfedés: $(if ($d2 -lt $k1 -or $k2 -lt $d1) { 'nincs' } else { 'VAN' })"
            if ($d2 -lt $k1 -or $k2 -lt $d1) { $rc = 0 } } }
    Add-K 'T102' 'DHCP split-scope: a DC01 és a Kea hatóköre is aktív, a tartományok nem fednek át' $rc $ki
    if (-not @($KKi | Where-Object { $_ -like 'PASS*' }).Count) { [void]$KKi.Add('FAIL  (nem futott le egy kereszt-teszt sem)'); $script:KHiba++ }
    $KOsszes = if ($KHiba -eq 0) { 'OSSZESITES: minden teszt PASS' } else { "OSSZESITES: $KHiba FAIL" }
    [void]$KKi.Add(''); [void]$KKi.Add($KOsszes)
    $KFajl = Join-Path $NaploMappa "$Elotag`_kereszt_T101-T108.txt"
    [IO.File]::WriteAllLines($KFajl, [string[]]$KKi, (New-Object Text.UTF8Encoding $true))
    Write-Host "Kereszt: $KOsszes -> $KFajl"
    if ($KHiba -eq 0) { Write-Host 'EREDMÉNY: minden teszt PASS (kereszt-fázis)'; exit 0 }; Write-Host "EREDMÉNY: HIBA (kereszt FAIL: $KHiba)"; exit 1
}

# ---------------- Linux: a teszt_T101-T108.sh az LNX01-en ----------------
$e = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
$k = & scp @Ssh -P $SshPort (Join-Path $Gyoker 'forraskod\linux\teszt_T101-T108.sh') "$LinuxFelh@127.0.0.1:/tmp/teszt_T101-T108.sh" 2>&1 | ForEach-Object { "$_" } | Out-String
if ($LASTEXITCODE -ne 0) { $ErrorActionPreference = $e; throw "scp hiba: $k" }
# a sudo-jelszót a szkript a bemenet első sorából olvassa (így a távoli parancsban nincs beágyazott idézőjel)
# a csövön átadott jelszó elejéről a BOM-ot, végéről a \r-t a vendégen levágjuk (UTF-8 kódlapú konzolból ezek is átmennek)
$LxKi = $LinuxJelszo | & ssh @Ssh -p $SshPort "$LinuxFelh@127.0.0.1" "sed -e '1s/^\xEF\xBB\xBF//' -e 's/\r`$//' | { sed -i 's/\r$//' /tmp/teszt_T101-T108.sh; $(if ($Paros) { 'KERESZT_KULON=1 ' })timeout 1500 bash /tmp/teszt_T101-T108.sh; }" 2>&1 | ForEach-Object { "$_" } | Out-String
$LxRc = $LASTEXITCODE; $ErrorActionPreference = $e
$LxFajl = Join-Path $NaploMappa "$Elotag`_linux_T101-T108.txt"
[IO.File]::WriteAllText($LxFajl, "$Fej`r`n$LxKi`r`nKILEPESI KOD: $LxRc`r`n", (New-Object Text.UTF8Encoding $true))
$LxKi -split "`n" | Where-Object { $_ -match '^(PASS|FAIL|ATHELYEZVE|OSSZESITES)' } | ForEach-Object { Write-Host $_.TrimEnd() }
Write-Host "Linux: RC $LxRc -> $LxFajl"

if ($LxRc -eq 0 -and -not ([regex]::Matches($LxKi, '(?m)^PASS ')).Count) { Write-Host 'FAIL  (nem futott le egy Linux-teszt sem)'; $LxRc = 1 }
if ($WinHiba -eq 0 -and $LxRc -eq 0) { Write-Host "EREDMÉNY: minden teszt PASS$(if ($Oldal -eq 'Linux') { ' (Linux-oldal)' })"; exit 0 }
Write-Host "EREDMÉNY: HIBA (Windows FAIL: $WinHiba, Linux RC: $LxRc)"; exit 1
