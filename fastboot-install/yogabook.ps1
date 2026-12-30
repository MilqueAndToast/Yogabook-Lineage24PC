# Windows side: back up the tablet, open its BIOS, install, and update the start partition.
# usage: .\yogabook.ps1 ACTION [-NoRoot] [-Kit FOLDER] [-Backup FOLDER] [-Minutes 60]
#   Check        show whether the tablet is seen, and check the kit's files. Changes nothing.
#   Backup       start the backup program on the tablet (stock Android installed) and copy the result to the PC
#   Bios         restart the tablet into its BIOS settings
#   Install      ERASES the tablet's Android data, writes Android 17 and starts it once
#   MakeDefault  always start Android 17 (run this after it has started well once)
#   Update       write only the start partition again, for example after changing a fix
#   Fastboot     restart a running Android 17 into fastboot, without buttons (needs USB debugging)
#   -NoRoot      with Install or Update: use the start partition that never starts KernelSU (root)
param(
    [Parameter(Mandatory)][ValidateSet('Check', 'Backup', 'Bios', 'Install', 'MakeDefault', 'Update', 'Fastboot')][string]$Action, [switch]$NoRoot,
    [string]$Kit = '.\kit', [string]$Backup = '.\yogabook-backup', [int]$Minutes = 60,
    [string]$Serial, [string]$DnxSerial   # only needed if your tablet's serial number does not start with YETI
)
$ErrorActionPreference = 'Stop'; $boot = if ($NoRoot) { 'bootloader2-noroot.img' } else { 'bootloader2.img' }
$normal = if ($Serial) { '^' + [regex]::Escape($Serial) + '$' } else { '^YETI[0-9A-Z]+$' }
$dnx = if ($DnxSerial) { '^' + [regex]::Escape($DnxSerial) + '$' } else { '^YETI-[0-9A-Z]+$' }
foreach ($c in 'adb', 'fastboot') { if (-not (Get-Command $c -ErrorAction Ignore)) { throw "$c not found; install Google's platform-tools and add them to PATH" } }

function Test-Sums([string]$Folder, [string[]]$Only) {
    $sums = Join-Path $Folder 'SHA256SUMS.txt'; if (-not (Test-Path $sums)) { throw "$sums not found" }
    $lines = Get-Content $sums | Where-Object { $_ -match '^([0-9a-f]{64})\s+\*?(.+)$' } | ForEach-Object { [pscustomobject]@{ Sum = $_.Substring(0, 64); Name = $_.Substring(64).Trim(' ', '*') } }
    if ($Only) { $lines = $lines | Where-Object { $_.Name -in $Only }; if (@($lines).Count -ne $Only.Count) { throw "$sums does not list: $Only" } }
    foreach ($l in $lines) {
        $f = Join-Path $Folder $l.Name
        if (-not (Test-Path $f) -or (Get-FileHash $f).Hash.ToLower() -ne $l.Sum) { throw "$f is missing or damaged; nothing was written" }
    }
    Write-Host "$(@($lines).Count) files in $Folder match their checksums"
}
function Get-Tablet([string]$Pattern) {
    $m = @(fastboot devices | ForEach-Object { ($_ -split '\s+')[0] } | Where-Object { $_ -match $Pattern })
    if ($m.Count -gt 1) { throw 'more than one tablet is connected; unplug the others' }
    $m | Select-Object -First 1
}
function Invoke-Fastboot([string[]]$Arguments) {
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & fastboot @Arguments 2>&1 | ForEach-Object { Write-Host "  $_" }; $code = $LASTEXITCODE; $ErrorActionPreference = $old
    if ($code -ne 0) { throw "fastboot $($Arguments[2..9] -join ' ') failed with code $code. The tablet was not restarted; run the same action again." }
}
function Test-Answer([string]$Id) {   # listed is not enough: it must answer, and be this tablet model
    $log = New-TemporaryFile
    $p = Start-Process fastboot -ArgumentList '-s', $Id, 'getvar', 'product' -NoNewWindow -PassThru -RedirectStandardError $log -RedirectStandardOutput "$log.out"
    if (-not $p.WaitForExit(5000)) { $p.Kill(); $p.WaitForExit(); $r = $false } else { $r = (Get-Content $log -Raw) -match 'product:\s*r2_cht_ffd' }
    Remove-Item $log, "$log.out" -ErrorAction Ignore; $r
}
function Wait-Tablet {
    Write-Host "Waiting for the tablet in fastboot or DnX mode (up to $Minutes minutes)"
    $end = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $end) {
        if ($id = Get-Tablet $normal) { if (Test-Answer $id) { Write-Host "Tablet ready: $id"; return $id } }
        elseif ($id = Get-Tablet $dnx) {
            $loader = Join-Path $Kit 'tablet\loader.efi'
            if (-not (Test-Path $loader)) { throw "the tablet is in DnX mode, which needs $loader (made by backup/prepare.sh)" }
            Write-Host 'Tablet is in DnX mode; sending its own fastboot program'
            Invoke-Fastboot '-s', $id, 'flash', 'osloader', $loader; Invoke-Fastboot '-s', $id, 'boot', $loader; Start-Sleep 5
        }
        Start-Sleep 1
    }
    throw 'tablet not seen; nothing was written'
}

switch ($Action) {
    'Check' {
        Write-Host "fastboot sees: $((fastboot devices) -join '; ')"; Write-Host "adb sees: $((adb devices | Select-Object -Skip 1) -join '; ')"
        if (Test-Path $Kit) { Test-Sums $Kit; if (Test-Path "$Kit\tablet") { Test-Sums "$Kit\tablet" } else { Write-Host "no $Kit\tablet yet; it is made after the backup" } }
    }
    'Backup' {
        $image = Join-Path $Kit 'backup-once.img'; if (-not (Test-Path $image)) { throw "$image not found (made by backup/build-backup.sh)" }
        if (Test-Path "$Backup\DONE") { throw "$Backup already holds a finished backup" }
        $id = Wait-Tablet; Invoke-Fastboot '-s', $id, 'boot', $image
        Write-Host 'The tablet now copies its partitions (about 10 minutes, black or logo screen), then restarts into Android.'
        $end = (Get-Date).AddMinutes($Minutes); $dev = $null
        while (-not $dev -and (Get-Date) -lt $end) {
            Start-Sleep 5
            foreach ($d in (adb devices | Select-String '^(\S+)\s+device$' | ForEach-Object { $_.Matches[0].Groups[1].Value })) {
                if ((adb -s $d shell getprop ro.product.model) -match 'YB1-X90' -and (adb -s $d shell 'ls /sdcard/yb-backup/DONE /sdcard/yb-backup/log.txt 2>/dev/null')) { $dev = $d; break }
            }
        }
        if (-not $dev) { throw 'the tablet did not come back with a backup; check that USB debugging is on and approved' }
        New-Item -ItemType Directory -Force $Backup | Out-Null
        adb -s $dev shell cat /sdcard/yb-backup/log.txt
        if (-not (adb -s $dev shell 'ls /sdcard/yb-backup/DONE 2>/dev/null')) { throw 'the backup did not finish; see the log above' }
        foreach ($f in (adb -s $dev shell 'ls /sdcard/yb-backup') | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notin 'efivars', 'DONE' }) {
            adb -s $dev pull "/sdcard/yb-backup/$f" "$Backup\$f"; if ($LASTEXITCODE -ne 0) { throw "copying $f failed" }
        }
        cmd /c "adb -s $dev exec-out ""tar -cf - -C /sdcard/yb-backup efivars"" > ""$Backup\efivars.tar"""
        Test-Sums $Backup; Set-Content "$Backup\DONE" complete
        Write-Host "Backup finished: $Backup. Keep a second copy somewhere else. Next: backup/prepare.sh"
    }
    'Bios' {
        Test-Sums "$Kit\tablet"; $id = Wait-Tablet
        Invoke-Fastboot '-s', $id, 'flash', 'oemvars', "$Kit\tablet\open-bios.txt"; Invoke-Fastboot '-s', $id, 'reboot'
    }
    'Install' {
        if (-not (Test-Path "$Backup\DONE")) { throw "no finished backup in $Backup; run the Backup action first" }
        Test-Sums $Kit; Test-Sums "$Kit\tablet"
        $parts = Get-ChildItem "$Kit\userdata-pieces\part-*.simg" | Sort-Object Name
        $listed = @(Get-Content "$Kit\SHA256SUMS.txt" | Where-Object { $_ -match 'part-\d+\.simg$' }).Count
        if ($parts.Count -eq 0 -or $parts.Count -ne $listed) { throw "$($parts.Count) pieces found, $listed expected" }
        Write-Host 'This ERASES the Android data on the tablet: apps, accounts, photos and files.' -ForegroundColor Yellow
        if ((Read-Host 'Type ERASE to go on') -cne 'ERASE') { throw 'stopped; nothing was written' }
        $id = Wait-Tablet; Write-Host "Do not unplug the tablet until this is finished. Start partition: $boot"
        Invoke-Fastboot '-s', $id, 'flash', 'bootloader2', "$Kit\$boot"
        $n = 0; foreach ($p in $parts) { $n++; Write-Host "piece $n of $($parts.Count)"; Invoke-Fastboot '-s', $id, 'flash', 'userdata', $p.FullName }
        Invoke-Fastboot '-s', $id, 'flash', 'oemvars', "$Kit\tablet\boot-entry-once.txt"; Invoke-Fastboot '-s', $id, 'reboot'
        Write-Host 'Written. The first start takes several minutes. When it works, run the MakeDefault action.'
    }
    'MakeDefault' {
        Test-Sums "$Kit\tablet"; $id = Wait-Tablet
        Invoke-Fastboot '-s', $id, 'flash', 'oemvars', "$Kit\tablet\boot-entry-default.txt"; Invoke-Fastboot '-s', $id, 'reboot'
    }
    'Fastboot' {
        $d = @(adb devices | Select-String '^(\S+)\s+device$' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Where-Object { adb -s $_ shell 'ls /vendor/bin/yogabook-fastboot.sh 2>/dev/null' })
        if ($d.Count -ne 1) { throw "$($d.Count) tablets with this kit found over adb, 1 expected; use DnX mode instead" }
        adb -s $d[0] shell setprop debug.yogabook.fastboot 1
        $id = Wait-Tablet; Write-Host 'To leave fastboot without changing anything: fastboot reboot'
    }
    'Update' {
        Test-Sums $Kit $boot; $id = Wait-Tablet
        Invoke-Fastboot '-s', $id, 'flash', 'bootloader2', "$Kit\$boot"; Invoke-Fastboot '-s', $id, 'reboot'
    }
}
