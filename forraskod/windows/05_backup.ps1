<#
  05_backup.ps1 – Automatikus, ütemezett mentés (Windows Server Backup / wbadmin) a DC01-en
  NordTech Kft. vizsgaremek – Windows Server 2022

  Előfeltétel: a VirtualBoxban a DC01-hez hozzáadott 2. virtuális lemez (min. 50 GB, dinamikus).
  A szkript:
    1. telepíti a Windows Server Backup szolgáltatást,
    2. az üres (RAW) 2. lemezt inicializálja és E: (MENTES) kötetként formázza,
    3. napi mentést ütemez 21:00-ra: C: kötet + rendszerállapot (benne az AD és a DNS).
#>

$ErrorActionPreference = 'Stop'

$Betujel = 'E'
$Idopont = '21:00'

# 1. Szolgáltatás telepítése
Install-WindowsFeature Windows-Server-Backup -IncludeManagementTools | Out-Null

# 2. Mentési lemez előkészítése (csak ha még nincs E: helyi lemezkötet)
#    Ha az E: betűt optikai meghajtó foglalja (friss VM-en a telepítő ISO-k DVD-meghajtói kapják a D:/E: betűt),
#    a wbadmin "removable media" hibát adna: a DVD-meghajtót áthelyezzük az első szabad betűre (Z:-től lefelé).
$Kotet = Get-Volume -DriveLetter $Betujel -ErrorAction SilentlyContinue   # szándékos: a hiány nem hiba
if ($Kotet -and $Kotet.DriveType -ne 'Fixed') {
    $Szabad = [char[]](90..70) | Where-Object { -not (Get-Volume -DriveLetter $_ -ErrorAction SilentlyContinue) } | Select-Object -First 1
    if (-not $Szabad) { throw "Az ${Betujel}: betűt $($Kotet.DriveType) eszköz foglalja, és nincs szabad betű az áthelyezéshez" }
    Get-CimInstance Win32_Volume -Filter "DriveLetter='${Betujel}:'" | Set-CimInstance -Property @{ DriveLetter = "${Szabad}:" }
    Write-Host "Az ${Betujel}: betűt foglaló $($Kotet.DriveType) eszköz áthelyezve: ${Szabad}:" -ForegroundColor Yellow
    $Kotet = $null
}
if ($Kotet -and $Kotet.FileSystemLabel -ne 'MENTES') {
    throw "Az ${Betujel}: kötet helyi lemez, de nem a MENTES kötet ($($Kotet.FileSystemLabel)) – meglévő partíciót a szkript nem formáz"
}
if (-not $Kotet) {
    # csak üres (RAW), nem rendszer-/rendszerindító, legalább 40 GB-os lemezt készítünk elő; meglévő partíciót soha nem formázunk
    $Lemez = Get-Disk | Where-Object { $_.PartitionStyle -eq 'RAW' -and -not $_.IsBoot -and -not $_.IsSystem -and $_.Size -ge 40GB } |
        Select-Object -First 1
    if (-not $Lemez) { throw 'Nincs üres (RAW, legalább 40 GB) lemez! A 00_vm_import.ps1 adja hozzá a DC01 2. virtuális lemezét.' }
    Initialize-Disk -Number $Lemez.Number -PartitionStyle GPT
    New-Partition -DiskNumber $Lemez.Number -UseMaximumSize -DriveLetter $Betujel |
        Format-Volume -FileSystem NTFS -NewFileSystemLabel 'MENTES' -Confirm:$false | Out-Null
    Write-Host "Mentési kötet kész: ${Betujel}:" -ForegroundColor Green
}

# 3. Ütemezett mentés beállítása
#    -addtarget     : hova mentsen (E: kötet)
#    -include:C:    : a C: meghajtó
#    -systemState   : rendszerállapot (registry, AD adatbázis, SYSVOL, DNS)
#    -schedule      : naponta ekkor fut
#    -quiet         : ne kérdezzen rá
#    Újrafuttatáskor a wbadmin hibát ad (-2: "a hely már hozzá van adva"), ezért ha az ütemezés
#    már létezik, kihagyjuk.
#    Csak akkor hagyjuk ki, ha a meglévő ütemezés pontosan a kívánt (időpont + E:/MENTES cél);
#    eltérés esetén kikapcsoljuk (a kész mentések megmaradnak) és újra beállítjuk.
$Szabaly = Get-WBPolicy -ErrorAction SilentlyContinue
$Rendben = $false
if ($Szabaly) {
    $Idok  = @(Get-WBSchedule -Policy $Szabaly | ForEach-Object { $_.ToString('HH:mm') })
    $Celok = @(Get-WBBackupTarget -Policy $Szabaly | ForEach-Object { "$($_.Label) $($_.Path)" })
    $Rendben = ($Idok -contains $Idopont) -and ($Celok -match 'MENTES|E:')
    if (-not $Rendben) {
        Write-Host "Eltérő mentési ütemezés ($($Idok -join ',') / $($Celok -join ',')) – újrabeállítás" -ForegroundColor Yellow
        $ErrorActionPreference = 'Continue'   # a natív stderr ne dobjon kivételt, a kilépési kódot nézzük
        $Kimenet = wbadmin disable backup -quiet 2>&1 | Out-String
        $ErrorActionPreference = 'Stop'
        if ($LASTEXITCODE -ne 0) { throw "wbadmin disable hiba ($LASTEXITCODE): $Kimenet" }
    }
}
if ($Rendben) {
    Write-Host "Az ütemezett mentés már be van állítva: $($Idok -join ', ') -> ${Betujel}: (MENTES)" -ForegroundColor Green
} else {
    $ErrorActionPreference = 'Continue'
    $Kimenet = wbadmin enable backup "-addtarget:${Betujel}:" -include:C: -systemState "-schedule:$Idopont" -quiet 2>&1 | Out-String
    $ErrorActionPreference = 'Stop'
    if ($LASTEXITCODE -ne 0) { throw "wbadmin hiba (kilépési kód: $LASTEXITCODE): $Kimenet" }
}

Write-Host "Kész: napi mentés $Idopont-kor a ${Betujel}: kötetre." -ForegroundColor Cyan
Write-Host 'Ellenőrzés: wbadmin get versions   |   azonnali próbamentés: wbadmin start backup -backupTarget:E: -include:C: -quiet' -ForegroundColor Cyan
