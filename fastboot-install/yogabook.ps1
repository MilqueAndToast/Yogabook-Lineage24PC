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
    [Parameter(Mandatory)][ValidateSet('Check', 'Backup', 'Bios', 'Install', 'MakeDefault', 'Update', 'Fastboot')][string]$Action, [switch]$NoRoot, [switch]$RestoreRadio,
    [string]$Kit = '.\kit', [string]$Backup = '.\yogabook-backup', [int]$Minutes = 60,
    [ValidatePattern('^[A-Za-z0-9_.-]+$')][string]$Serial, [ValidatePattern('^[A-Za-z0-9_.-]+$')][string]$DnxSerial
)
$ErrorActionPreference = 'Stop'
if ($RestoreRadio -and $Action -ne 'Update') { throw '-RestoreRadio requires Update' }
$boot = 'bootloader2'
if ($RestoreRadio) { $boot += '-radio' }
if ($NoRoot) { $boot += '-noroot' }
$boot += '.img'
$normal = if ($Serial) { '^' + [regex]::Escape($Serial) + '$' } else { '^YETI[0-9A-Z]+$' }
$dnx = if ($DnxSerial) { '^' + [regex]::Escape($DnxSerial) + '$' } else { '^YETI-[0-9A-Z]+$' }
foreach ($c in 'adb', 'fastboot') { if (-not (Get-Command $c -ErrorAction Ignore)) { throw "$c not found; install Google's platform-tools and add them to PATH" } }

function Get-Digest($Path) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf) -or !(Get-Item -LiteralPath $Path).Length) {
        throw "missing or empty file $Path"
    }
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Get-Identity([string]$Id) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::ASCII.GetBytes($Id))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Read-Sums($Path) {
    $result = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -cnotmatch '^([0-9a-f]{64})  ((?:userdata-pieces/)?[a-zA-Z0-9_][a-zA-Z0-9_.-]*)$' -or $result.ContainsKey($Matches[2])) {
            throw "invalid or duplicate checksum in $Path"
        }
        $result[$Matches[2]] = $Matches[1]
    }
    if (!$result.Count) { throw "empty checksum list in $Path" }
    $result
}
function Test-Sums($Folder, [string[]]$Only, $Manifest = 'SHA256SUMS.txt') {
    $sums = Read-Sums (Join-Path $Folder $Manifest)
    if (!$Only) { $Only = @($sums.Keys) }
    foreach ($name in $Only) {
        if (!$sums[$name] -or (Get-Digest (Join-Path $Folder $name)) -ne $sums[$name]) {
            throw "$name unlisted or damaged in $Folder"
        }
    }
    Write-Host "$($Only.Count) files in $Folder match their checksums"
}
function Get-PreparedIdentity {
    Test-Sums "$Kit\tablet" @('identity.txt', 'kit.sha256', 'loader.efi', 'boot-entry-once.txt',
        'boot-entry-default.txt', 'open-bios.txt', 'boot-order-original.txt')
    Test-Sums $Kit 'SHA256SUMS.txt' 'tablet\kit.sha256'
    $binding = @(Get-Content -LiteralPath "$Kit\tablet\identity.txt")
    if ($binding.Count -ne 3 -or ($binding -cnotmatch '^[0-9a-f]{64}$')) { throw 'invalid tablet identity' }
    if ($Serial) { Test-Identity $Serial }
    return $binding
}
function Test-Identity($Id) {
    if ($binding -and (Get-Identity $Id) -ne $binding[0]) { throw 'this kit belongs to another tablet' }
}
function Test-Backup($Folder) {
    $sums = Read-Sums "$Folder\SHA256SUMS.txt"
    foreach ($i in 1..13) {
        if (@($sums.Keys -cmatch "^p$i-[a-zA-Z0-9_.-]+\.img$").Count -ne 1) { throw "invalid backup for partition $i" }
    }
    foreach ($name in 'gpt-start.img', 'gpt-end.img', 'p1-android_bootloader.img', 'p2-android_bootloader2.img', 'p13-android_system.img') {
        if (!$sums[$name]) { throw "missing backup checksum for $name" }
    }
    if ($binding) {
        if ((Get-Content -LiteralPath "$Folder\DONE" -Raw).Trim() -cne 'complete' -or
            (Get-Digest "$Folder\SHA256SUMS.txt") -ne $binding[1] -or (Get-Digest "$Folder\efivars.tar") -ne $binding[2]) {
            throw 'backup differs from the one used to prepare this kit'
        }
    }
    Test-Sums $Folder
}
function Invoke-Adb {
    & adb @args
    if ($LASTEXITCODE -ne 0) { throw 'adb command failed' }
}
function Save-Backup($Id) {
    $stage = "$Backup.partial-$([guid]::NewGuid())"
    New-Item -ItemType Directory -Path $stage | Out-Null
    try {
        $dir = '/sdcard/yb-backup'
        Invoke-Adb -s $Id pull "$dir/SHA256SUMS.txt" "$stage\SHA256SUMS.txt"
        $sums = Read-Sums "$stage\SHA256SUMS.txt"
        if (!$sums['efivars.tar']) { throw 'missing firmware archive checksum; rebuild backup-once.img' }
        foreach ($name in $sums.Keys) {
            if ($name -cnotmatch '^(gpt-(start|end)\.img|mmcblk0boot[01]\.img|p([1-9]|1[0-3])-[a-zA-Z0-9_.-]+\.img|efivars\.tar)$') {
                throw 'unexpected backup filename'
            }
            Invoke-Adb -s $Id pull "$dir/$name" "$stage\$name"
        }
        foreach ($name in 'log.txt', 'layout.txt', 'kernel.txt') { Invoke-Adb -s $Id pull "$dir/$name" "$stage\$name" }
        Set-Content -LiteralPath "$stage\device.sha256" -Encoding ASCII -Value (Get-Identity $Id)
        $line = "$(Get-Digest "$stage\device.sha256")  device.sha256"
        Add-Content -LiteralPath "$stage\SHA256SUMS.txt" -Encoding ASCII -Value $line
        Test-Backup $stage
        Set-Content -LiteralPath "$stage\DONE" -Encoding ASCII -Value complete
        Rename-Item -LiteralPath $stage -NewName (Split-Path -Leaf $Backup)
    } finally {
        if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    }
}
$binding = $null
function Get-Tablet([string]$Pattern) {
    $m = @(fastboot devices | ForEach-Object { ($_ -split '\s+')[0] } | Where-Object { $_ -cmatch $Pattern })
    if ($LASTEXITCODE -ne 0) { throw 'cannot list fastboot devices' }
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
    if (-not $p.WaitForExit(5000)) { $p.Kill(); $p.WaitForExit(); $r = $false } else { $r = $p.ExitCode -eq 0 -and (Get-Content $log -Raw) -cmatch '(?m)^(?:\(bootloader\) )?product:\s*r2_cht_ffd\s*$' }
    Remove-Item $log, "$log.out" -ErrorAction Ignore; $r
}
function Wait-Tablet {
    Write-Host "Waiting for the tablet in fastboot or DnX mode (up to $Minutes minutes)"
    $end = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $end) {
        if ($id = Get-Tablet $normal) {
            Test-Identity $id
            if (!(Test-Answer $id)) { throw 'cannot verify the fastboot product' }
            Write-Host 'Tablet ready'
            return $id
        }
        elseif ($id = Get-Tablet $dnx) {
            if (!$binding -or !$Serial -or !$DnxSerial) { throw 'DnX requires a prepared kit and both -Serial and -DnxSerial for this tablet' }
            if ($id -cnotmatch '^YETI-([0-9A-Z]+)$' -or "YETI$($Matches[1])" -cne $Serial) {
                throw 'cannot pair these DnX and normal serials safely; use normal fastboot'
            }
            $loader = Join-Path $Kit 'tablet\loader.efi'
            if (-not (Test-Path $loader)) { throw "the tablet is in DnX mode, which needs $loader (made by backup/prepare.sh)" }
            Write-Host 'Tablet is in DnX mode; sending its own fastboot program'
            Invoke-Fastboot '-s', $id, 'flash', 'osloader', $loader; Invoke-Fastboot '-s', $id, 'boot', $loader; Start-Sleep 5
        }
        Start-Sleep 1
    }
    throw 'timed out waiting for the selected fastboot device'
}

switch ($Action) {
    'Check' {
        Write-Host "fastboot sees: $((fastboot devices) -join '; ')"; Write-Host "adb sees: $((adb devices | Select-Object -Skip 1) -join '; ')"
        if (Test-Path $Kit) {
            Test-Sums $Kit
            if (Test-Path "$Kit\tablet") {
                $binding = Get-PreparedIdentity
                $id = Get-Tablet $normal
                if ($id) { Test-Identity $id }
            } else { Write-Host "no $Kit\tablet yet; it is made after the backup" }
        }
    }
    'Backup' {
        $image = Join-Path $Kit 'backup-once.img'; if (-not (Test-Path $image)) { throw "$image not found (made by backup/build-backup.sh)" }
        Test-Sums $Kit 'backup-once.img' 'backup-once.sha256'
        if (Test-Path -LiteralPath $Backup) { throw 'use a new backup directory' }
        $id = Wait-Tablet
        Invoke-Fastboot '-s', $id, 'boot', $image
        Write-Host 'Waiting for stock Android and the finished backup.'
        $done = $null
        $end = (Get-Date).AddMinutes($Minutes)
        while ((Get-Date) -lt $end) {
            Start-Sleep 5
            $online = @(Invoke-Adb devices | Where-Object { $_ -cmatch ('^' + [regex]::Escape($id) + '\s+device$') })
            if ($online.Count -ne 1) { continue }
            $model = (Invoke-Adb -s $id shell getprop ro.product.model)
            if ($model -cnotmatch '^(Lenovo )?YB1-X90F\s*$') { throw 'expected stock YB1-X90F' }
            $done = Invoke-Adb -s $id shell 'cat /sdcard/yb-backup/DONE 2>/dev/null || true'
            if ($done -and $done.Trim() -ceq 'complete') { break }
        }
        if (!$done -or $done.Trim() -cne 'complete') { throw 'no completed backup on the same tablet; check USB debugging and the backup log' }
        Save-Backup $id
        Write-Host "Backup finished: $Backup. Keep a second copy somewhere else. Next: backup/prepare.sh"
    }
    'Bios' {
        $binding = Get-PreparedIdentity; $id = Wait-Tablet
        Invoke-Fastboot '-s', $id, 'flash', 'oemvars', "$Kit\tablet\open-bios.txt"; Invoke-Fastboot '-s', $id, 'reboot'
    }
    'Install' {
        if (-not (Test-Path "$Backup\DONE")) { throw "no finished backup in $Backup; run the Backup action first" }
        $binding = Get-PreparedIdentity
        Test-Backup $Backup
        Test-Sums $Kit
        if (!(Read-Sums "$Kit\SHA256SUMS.txt")[$boot]) { throw 'missing boot image checksum' }
        $parts = @(Get-ChildItem -LiteralPath "$Kit\userdata-pieces" -Filter 'part-*.simg' -File | Sort-Object Name)
        $listed = @((Read-Sums "$Kit\SHA256SUMS.txt").Keys -cmatch '^userdata-pieces/part-\d+\.simg$' | Sort-Object)
        if (!$parts.Count -or $parts.Count -ne $listed.Count) { throw 'missing or extra userdata pieces' }
        for ($i = 0; $i -lt $parts.Count; $i++) {
            $name = 'part-{0:D2}.simg' -f ($i+1)
            if ($parts[$i].Name -cne $name -or $listed[$i] -cne "userdata-pieces/$name") { throw 'wrong userdata sequence' }
        }
        Write-Host 'This ERASES the Android data on the tablet: apps, accounts, photos and files.' -ForegroundColor Yellow
        if ((Read-Host 'Type ERASE to go on') -cne 'ERASE') { throw 'stopped; nothing was written' }
        $id = Wait-Tablet; Write-Host "Do not unplug the tablet until this is finished. Start partition: $boot"
        Invoke-Fastboot '-s', $id, 'flash', 'bootloader2', "$Kit\$boot"
        $n = 0; foreach ($p in $parts) { $n++; Write-Host "piece $n of $($parts.Count)"; Invoke-Fastboot '-s', $id, 'flash', 'userdata', $p.FullName }
        Invoke-Fastboot '-s', $id, 'flash', 'oemvars', "$Kit\tablet\boot-entry-once.txt"; Invoke-Fastboot '-s', $id, 'reboot'
        Write-Host 'Written. The first start takes several minutes. When it works, run the MakeDefault action.'
    }
    'MakeDefault' {
        $binding = Get-PreparedIdentity; $id = Wait-Tablet
        Invoke-Fastboot '-s', $id, 'flash', 'oemvars', "$Kit\tablet\boot-entry-default.txt"; Invoke-Fastboot '-s', $id, 'reboot'
    }
    'Fastboot' {
        $binding = Get-PreparedIdentity
        $d = @(Invoke-Adb devices | Select-String '^(\S+)\s+device$' | ForEach-Object { $_.Matches[0].Groups[1].Value } | Where-Object { (Get-Identity $_) -eq $binding[0] -and (Invoke-Adb -s $_ shell 'ls /vendor/bin/yogabook-fastboot.sh 2>/dev/null || true') })
        if ($d.Count -ne 1) { throw "$($d.Count) tablets with this kit found over adb, 1 expected; use DnX mode instead" }
        Invoke-Adb -s $d[0] shell setprop debug.yogabook.fastboot 1
        $id = Wait-Tablet; Write-Host 'To leave fastboot without changing anything: fastboot reboot'
    }
    'Update' {
        $binding = Get-PreparedIdentity
        Test-Sums $Kit $boot
        $id = Wait-Tablet
        Invoke-Fastboot '-s', $id, 'flash', 'bootloader2', "$Kit\$boot"; Invoke-Fastboot '-s', $id, 'reboot'
    }
}
