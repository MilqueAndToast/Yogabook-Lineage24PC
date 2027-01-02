# Offline, no Pester or platform-tools required. All USB and prompt paths are stubbed.
$ErrorActionPreference = 'Stop'
$installer = Join-Path $PSScriptRoot '..\yogabook.ps1'
$work = New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid()))
$kitDir = "$work\kit"
$copy = "$work\backup"
$source = "$work\source"
$tablet = "$kitDir\tablet"
$pieces = "$kitDir\userdata-pieces"
$state = @{ devices = @('YETIA'); model = 'YB1-X90F'; product = 'r2_cht_ffd'; answer = 'ERASE'; code = 0 }
function Start-Sleep {}
function Get-Date {
    $state.clock += 20
    [datetime]::Today.AddSeconds($state.clock)
}
function Read-Host { $state.answer }
function Start-Process {
    param($FilePath, $ArgumentList, [switch]$NoNewWindow, [switch]$PassThru, $RedirectStandardError, $RedirectStandardOutput)
    if ($FilePath -ne 'fastboot' -or $ArgumentList[2] -ne 'getvar') { throw 'unexpected process' }
    Set-Content $RedirectStandardError "product: $($state.product)"
    $proc = [pscustomobject]@{ ExitCode = $state.code }
    $proc | Add-Member ScriptMethod WaitForExit { $true }
    $proc
}
function fastboot {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'devices') { foreach ($unit in $state.devices) { "$unit fastboot" }; return }
    $state.writes += ,($args -join ' ')
    if ($state.fault -and ($args -join ' ') -match $state.fault) { $global:LASTEXITCODE = 1 }
    if ($args[2] -eq 'boot' -and $args[1] -eq 'YETI-A') { $state.devices = @('YETIA') }
}
function adb {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'devices') { 'YETIB device'; if (!$state.wrongAdb) { 'YETIA device' }; return }
    if ($args[1] -cne 'YETIA') { throw 'wrong adb unit' }
    switch ($args[2]) {
        pull {
            $file = Split-Path $args[3] -Leaf
            if ($file -eq $state.interrupt) { $global:LASTEXITCODE = 1; return }
            Copy-Item -LiteralPath "$source\$file" -Destination $args[4]
        }
        shell {
            if ($args[3] -eq 'getprop') { $state.model }
            elseif ($args[3] -like 'cat *') { 'complete' }
            elseif ($args[3] -like 'ls *') { 'present' }
            elseif ($args[3] -eq 'setprop') { $state.writes += 'setprop' }
            else { throw 'unexpected adb shell' }
        }
        default { throw 'unexpected adb command' }
    }
}
function Assert-True($Result, $Message) { if (!$Result) { throw $Message } }
function Hash($File) { (Get-FileHash -LiteralPath $File).Hash.ToLowerInvariant() }
function Write-Sums($Folder, $Files, $OutputName = 'SHA256SUMS.txt') {
    $lines = foreach ($file in $Files) { "$(Hash "$Folder\$file")  $file" }
    Set-Content "$Folder\$OutputName" -Encoding ASCII -Value $lines
}
function Exercise($Operation, $Failure = '', $Writes = 0, $Options = @{}) {
    $state.writes = @()
    $reason = ''
    try { & $installer $Operation -Minutes 1 -Kit $kitDir -Backup $copy @Options *> $null }
    catch { $reason = $_.Exception.Message }
    Assert-True ((!$Failure -and !$reason) -or ($Failure -and $reason -match $Failure)) "$Operation expected '$Failure', got '$reason'"
    Assert-True ($state.writes.Count -eq $Writes) "$Operation unexpected writes $($state.writes)"
    $state.cases++
}
$oldPath = $env:PATH
$oldCode = $global:LASTEXITCODE
try {
    $env:PATH = '' # even a missed mock cannot reach platform-tools
    New-Item -ItemType Directory $tablet, $pieces, $source -Force | Out-Null
    $images = @('bootloader2.img', 'bootloader2-noroot.img', 'bootloader2-radio.img', 'bootloader2-radio-noroot.img')
    $all = $images + @('userdata-pieces/part-01.simg','userdata-pieces/part-02.simg')
    foreach ($file in $all + 'backup-once.img') { Set-Content "$kitDir\$file" $file }
    Write-Sums $kitDir $all
    Write-Sums $kitDir @('backup-once.img') 'backup-once.sha256'
    Add-Content "$kitDir\backup-once.img" damaged
    Exercise Backup 'damaged'
    Set-Content "$kitDir\backup-once.img" 'backup-once.img'
    $files = @('gpt-start.img','gpt-end.img','efivars.tar','p1-android_bootloader.img','p2-android_bootloader2.img','p13-android_system.img')
    foreach ($i in 3..12) { $files += "p$i-sample.img" }
    foreach ($file in $files + @('log.txt','layout.txt','kernel.txt')) { Set-Content "$source\$file" $file }
    Write-Sums $source $files
    $state.wrongAdb = $true
    Exercise Backup 'no completed backup' 1
    $state.wrongAdb = $false
    $state.model = 'YB1-X90L'
    Exercise Backup 'expected stock' 1
    $state.model = 'Lenovo YB1-X90F'
    $state.interrupt = 'efivars.tar'
    Exercise Backup 'adb command failed' 1
    Assert-True (!(Test-Path "$copy\DONE")) 'interrupted backup marked complete'
    $state.interrupt = ''
    Set-Content "$source\gpt-end.img" damaged
    Exercise Backup 'damaged' 1
    Set-Content "$source\gpt-end.img" 'gpt-end.img'
    Exercise Backup '' 1
    Exercise Backup 'new backup directory'
    $entries = @('identity.txt','kit.sha256','loader.efi','boot-entry-once.txt','boot-entry-default.txt','boot-order-original.txt','open-bios.txt')
    $entries[2..6] | ForEach-Object { Set-Content "$tablet\$_" $_ }
    Set-Content "$tablet\identity.txt" @((Get-Content "$copy\device.sha256"),(Hash "$copy\SHA256SUMS.txt"),(Hash "$copy\efivars.tar"))
    Write-Sums $kitDir @('SHA256SUMS.txt') 'tablet\kit.sha256'
    Write-Sums $tablet $entries
    Exercise Check
    $state.devices = @()
    Exercise Update 'timed out'
    $state.devices = @('YETIB')
    foreach ($op in 'Bios','Install','MakeDefault','Update') { Exercise $op 'another tablet' }
    $state.devices = @('YETIA','YETIB')
    Exercise Update 'more than one'
    $state.devices = @('YETI-A')
    Exercise Update 'DnX requires'
    Exercise Update 'another tablet' 0 @{Serial='YETIB'; DnxSerial='YETI-A'}
    $state.devices = @('YETI-B')
    Exercise Update 'cannot pair' 0 @{Serial='YETIA'; DnxSerial='YETI-B'}
    $state.devices = @('YETI-A')
    Exercise Update '' 4 @{Serial='YETIA'; DnxSerial='YETI-A'}
    $state.product = 'r2_cht_ffd_other'
    Exercise Update 'verify the fastboot product'
    $state.product = 'r2_cht_ffd'; $state.code = 1
    Exercise Update 'verify the fastboot product'
    $state.code = 0
    Set-Content "$kitDir\bootloader2.img" 'another unit'
    Exercise Update 'damaged'
    Write-Sums $kitDir $all
    Exercise Update 'damaged'
    Set-Content "$kitDir\bootloader2.img" 'bootloader2.img'
    Write-Sums $kitDir $all
    Add-Content "$kitDir\SHA256SUMS.txt" (Get-Content "$kitDir\SHA256SUMS.txt")[0]
    Exercise Update 'damaged'
    Write-Sums $kitDir @('SHA256SUMS.txt') 'tablet\kit.sha256'
    Write-Sums $tablet $entries
    Exercise Update 'duplicate'
    Write-Sums $kitDir $all
    Write-Sums $kitDir @('SHA256SUMS.txt') 'tablet\kit.sha256'
    Write-Sums $tablet $entries
    Add-Content "$copy\SHA256SUMS.txt" 'extra'
    Exercise Install 'invalid'
    Write-Sums $copy ($files + 'device.sha256')
    Set-Content "$copy\p3-sample.img" 'broken'
    Exercise Install 'damaged'
    Set-Content "$copy\p3-sample.img" 'p3-sample.img'
    $saved = Get-Content "$tablet\loader.efi"
    Set-Content "$tablet\loader.efi" corrupt
    Exercise Bios 'damaged'
    Set-Content "$tablet\loader.efi" $saved
    Set-Content "$pieces\part-02.simg" bad
    Exercise Install 'damaged'
    Set-Content "$pieces\part-02.simg" 'userdata-pieces/part-02.simg'
    Set-Content "$pieces\part-03.simg" stale
    Exercise Install 'extra userdata'
    Remove-Item -LiteralPath "$pieces\part-03.simg"
    $state.answer = 'no'
    Exercise Install 'stopped'
    $state.answer = 'ERASE'
    $state.fault = 'part-02'
    Exercise Install 'failed with code' 3
    Assert-True (!($state.writes -match 'reboot|oemvars')) 'reboot after failure'
    $state.fault = ''
    Exercise Install '' 5
    Assert-True ($state.writes[1] -match 'part-01' -and $state.writes[4] -match 'reboot') 'retry order'
    $state.fault = 'bootloader2'
    Exercise Update 'failed with code' 1
    $state.fault = ''
    Exercise Fastboot '' 1
    Exercise MakeDefault '' 2
    foreach ($radio in $true,$false) {
        foreach ($rootOff in $true,$false) {
            Exercise Update '' 2 @{RestoreRadio=$radio; NoRoot=$rootOff}
            Assert-True (($state.writes[0] -match '-noroot') -eq $rootOff -and ($state.writes[0] -match '-radio') -eq $radio) 'wrong update'
        }
    }
    "Installer simulation passed $($state.cases) cases"
} finally {
    $env:PATH = $oldPath
    $global:LASTEXITCODE = $oldCode
    Remove-Item -LiteralPath $work.FullName -Recurse -Force
}
