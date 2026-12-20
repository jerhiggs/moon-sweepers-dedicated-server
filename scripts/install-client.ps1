param(
    [ValidateSet('Install','Launch','Shortcut','Uninstall','Recover')][string]$Action='Install',
    [Parameter(Mandatory=$true)][string]$GamePath,
    [string]$ServerId='',
    [ValidateSet('','jeremy')][string]$Profile='',
    [switch]$Launch,
    [switch]$NoDesktopShortcut,
    [string]$ShortcutPath=''
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'client-transaction.ps1')
$gameDirectory=(Resolve-Path -LiteralPath $GamePath).Path
$gameExe=Join-Path $gameDirectory 'MoonSweepers.exe'
$proxy=Join-Path $gameDirectory 'version.dll'
$recordPath=Join-Path $gameDirectory 'moon-client-install.json'
$artifact=Join-Path (Split-Path -Parent $PSScriptRoot) 'native\out\version.dll'
$launcherSource=Join-Path $PSScriptRoot 'launch-client.ps1'
$installedLauncher=Join-Path $gameDirectory 'moon-client-launch.ps1'
$installedHelper=Join-Path $gameDirectory 'moon-client-transaction.ps1'
$helperSource=Join-Path $PSScriptRoot 'client-transaction.ps1'
if (-not (Test-Path -LiteralPath $gameExe -PathType Leaf)) { throw 'Select the folder containing MoonSweepers.exe.' }
$record=$null
Assert-MoonRegular $gameDirectory
$lockPath=Join-Path $gameDirectory '.moon-client.lock'
Assert-MoonRegular $lockPath
if ($Profile -and $ServerId) {throw 'Select automatic profile or a manual server ID, not both.'}
if ($ServerId -and ($ServerId -notmatch '^\d{17}$' -or (([UInt64]::Parse($ServerId) -shr 52) -band 15) -notin 3,4)) { throw 'ServerId must be the server SteamID shown by the server status command.' }
function Get-RecordValue([string]$Name) {
    if ($record -and $record.PSObject.Properties[$Name]) { return $record.PSObject.Properties[$Name].Value }
    return $null
}
function Save-Record {
    $temporaryRecord=Join-Path $gameDirectory ('.moon-client-install-'+[Guid]::NewGuid().ToString('N')+'.tmp')
    try {
        $record | ConvertTo-Json | Set-Content -LiteralPath $temporaryRecord -Encoding UTF8
        Move-Item -LiteralPath $temporaryRecord -Destination $recordPath -Force
    } finally {
        if (Test-Path -LiteralPath $temporaryRecord) { Remove-Item -LiteralPath $temporaryRecord }
    }
}
function Install-Launcher {
    if (-not (Test-Path -LiteralPath $launcherSource -PathType Leaf)) { throw 'The release is missing scripts/launch-client.ps1.' }
    $sourceHash=(Get-FileHash -LiteralPath $launcherSource -Algorithm SHA256).Hash
    if (Test-Path -LiteralPath $installedLauncher) {
        $existingHash=(Get-FileHash -LiteralPath $installedLauncher -Algorithm SHA256).Hash
        if ($existingHash -ne $sourceHash -and $existingHash -ne (Get-RecordValue 'launcher_sha256')) { throw 'moon-client-launch.ps1 already exists and was changed or belongs to another installation.' }
    }
    if ((Test-Path -LiteralPath $installedHelper) -and (Get-MoonHash $installedHelper) -ne (Get-RecordValue 'helper_sha256')) { throw 'Installed client helper changed or belongs to another installation.' }
    Copy-Item -LiteralPath $helperSource -Destination $installedHelper -Force
    $record | Add-Member -NotePropertyName helper_sha256 -NotePropertyValue (Get-MoonHash $helperSource) -Force
    Copy-Item -LiteralPath $launcherSource -Destination $installedLauncher -Force
    $record | Add-Member -NotePropertyName launcher_sha256 -NotePropertyValue $sourceHash -Force
    Save-Record
}
function New-ClientShortcut {
    if (-not $record.server_id -and (Get-RecordValue 'join_profile') -ne 'jeremy') { throw 'Pass -ServerId with the current server SteamID to create the join shortcut.' }
    if (-not $ShortcutPath) { $ShortcutPath=Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'Join Moon Sweepers.lnk' }
    $ShortcutPath=[IO.Path]::GetFullPath($ShortcutPath)
    if ([IO.Path]::GetExtension($ShortcutPath) -ne '.lnk' -or -not (Test-Path -LiteralPath (Split-Path -Parent $ShortcutPath) -PathType Container)) { throw 'ShortcutPath must name a .lnk file in an existing folder.' }
    $powershell=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $shortcutArguments='-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "'+$installedLauncher+'" -ShowErrors'
    $shell=New-Object -ComObject WScript.Shell
    $shortcut=$shell.CreateShortcut($ShortcutPath)
    if (Test-Path -LiteralPath $ShortcutPath) {
        $recorded=(Get-RecordValue 'shortcut_path') -eq $ShortcutPath -and (Get-RecordValue 'shortcut_sha256') -eq (Get-FileHash -LiteralPath $ShortcutPath -Algorithm SHA256).Hash
        if (-not $recorded) { throw 'That shortcut already exists and belongs to another application or was changed.' }
    }
    Install-Launcher
    $shortcut.TargetPath=$powershell
    $shortcut.Arguments=$shortcutArguments
    $shortcut.WorkingDirectory=$gameDirectory
    $shortcut.IconLocation=$gameExe+',0'
    $shortcut.Description='Join your Moon Sweepers server'
    $shortcut.Save()
    $record | Add-Member -NotePropertyName shortcut_path -NotePropertyValue $ShortcutPath -Force
    $record | Add-Member -NotePropertyName shortcut_sha256 -NotePropertyValue (Get-FileHash -LiteralPath $ShortcutPath -Algorithm SHA256).Hash -Force
    Save-Record
    Write-Output ('Created join shortcut: '+$ShortcutPath)
}
if ($Action -eq 'Launch') {
    if ($ServerId) {throw 'Update the target with -Action Shortcut first.'}
    & $launcherSource -GamePath $gameDirectory
    return
}
$installLock=[IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
$recoveryPath=Join-Path $gameDirectory '.moon-client-recovery.json'
function Complete-Restore($Directory,$Paths) {
    if (-not (Test-Path -LiteralPath $recoveryPath)) { New-MoonRecovery $gameDirectory $Directory $Paths }
    $pending=Read-MoonRecovery $gameDirectory
    if ($pending.directory -ne $Directory -or (Compare-Object @($pending.paths) @($Paths))) { throw 'Recovery transaction identity differs; no files restored.' }
    Restore-MoonTransaction $pending.directory $pending.paths
    Remove-Item -LiteralPath $recoveryPath -Force
}
try {
    Assert-MoonClosed
    if (Test-Path -LiteralPath $recoveryPath) {
        if ($Action -notin @('Uninstall','Recover')) {throw 'Pending transaction: use -Action Recover (or Uninstall) to restore the prior installation. No launch or install is allowed.'}
        $pending=Read-MoonRecovery $gameDirectory
        Complete-Restore $pending.directory $pending.paths
        $installLock.Dispose()
        Write-Output 'Completed interrupted restore; backups retained.'
        return
    }
    if ($Action -eq 'Recover') { $installLock.Dispose();Write-Output 'No pending transaction; no files changed.';return }
    if (Test-Path -LiteralPath $recordPath) {$record=Get-Content -LiteralPath $recordPath -Raw -Encoding UTF8 | ConvertFrom-Json}
} catch {$installLock.Dispose();throw}
if ($Action -eq 'Uninstall') {
    try {
        if (-not $record -or (Get-RecordValue 'schema') -ne 2) { throw 'No reversible installation record. Upgrade with this installer first; no files were removed.' }
        $backup=[string](Get-RecordValue 'rollback_directory')
        Assert-MoonRegular (Join-Path $gameDirectory '.moon-client-backups')
        $backupBase=[IO.Path]::GetFullPath((Join-Path $gameDirectory '.moon-client-backups'))+[IO.Path]::DirectorySeparatorChar
        if (-not [IO.Path]::GetFullPath($backup).StartsWith($backupBase,[StringComparison]::OrdinalIgnoreCase) -or [IO.Path]::GetFileName($backup) -notmatch '^[a-f0-9]{32}$') { throw 'Invalid rollback directory.' }
        $targets=@($proxy,$recordPath,$installedLauncher,$installedHelper)
        foreach ($pair in @(@($proxy,'sha256'),@($installedLauncher,'launcher_sha256'),@($installedHelper,'helper_sha256'))) {
            if ((Test-Path -LiteralPath $pair[0]) -and (Get-MoonHash $pair[0]) -ne (Get-RecordValue $pair[1])) { throw ('Owned file changed; refusing restore: '+$pair[0]) }
        }
        $ownedShortcut=Get-RecordValue 'shortcut_path'
        if ($ownedShortcut) {
            if ([IO.Path]::GetExtension($ownedShortcut) -ne '.lnk') { throw 'Invalid recorded shortcut.' }
            if ((Test-Path -LiteralPath $ownedShortcut) -and (Get-MoonHash $ownedShortcut) -ne (Get-RecordValue 'shortcut_sha256')) { throw 'Shortcut changed; refusing restore.' }
            $targets+=$ownedShortcut
        }
        $previousShortcut=Get-RecordValue 'previous_shortcut_path'
        if ($previousShortcut) {
            if ([IO.Path]::GetFullPath($previousShortcut) -ne $previousShortcut -or [IO.Path]::GetExtension($previousShortcut) -ne '.lnk' -or $previousShortcut -eq $ownedShortcut) { throw 'Invalid previous shortcut.' }
            if (Test-Path -LiteralPath $previousShortcut) { throw 'Previous shortcut location is occupied; refusing restore.' }
            $targets+=$previousShortcut
        }
        Complete-Restore $backup $targets
        Write-Output 'Restored the exact prior installation (or original absence). Saves and Steam settings were untouched. Backups retained.'
    } finally { $installLock.Dispose() }
    return
}
$transaction=$null
try {
    # A copied directory is NOT a safe Steam launch route or a separate save.
    $playerSid=''
    if ($env:OS -eq 'Windows_NT') {
        $playerSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if ((Get-RecordValue 'player_sid') -and (Get-RecordValue 'player_sid') -ne $playerSid) { throw 'This client installation belongs to another Windows player. No ownership was changed.' }
    }
    $registered=Get-MoonSteamInstall
    if (-not $gameDirectory.Equals($registered.game,[StringComparison]::OrdinalIgnoreCase)) { throw 'GamePath is not the registered Steam installation. Copied-client launching is not supported.' }
    $supported=@{'14F711A6A3B1B7CD803A03F85CC6C6201C5B546AB9B90329533F5CB8AE2E7F13'='1.0.5';'106B28AA7DEEF1054639A5F48C2C3AE9623A309E0E49631D8B5DFA29A6D5B88F'='1.0.6';'F76BD4F373CCE1A0CBFD9776AEC62C4CC3F81DB83AA64F4F889023C014744E59'='1.0.7 candidate';'900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7'='1.1 candidate';'f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'='1.1.1 candidate'}
    if (-not $supported.ContainsKey((Get-FileHash -LiteralPath (Join-Path $gameDirectory 'GameAssembly.dll') -Algorithm SHA256).Hash)) { throw 'Unknown game hash; no files changed.' }
    $makeShortcut=($Action -eq 'Shortcut' -or ($Action -eq 'Install' -and -not $NoDesktopShortcut -and ($ServerId -or $Profile -or (Get-RecordValue 'server_id') -or (Get-RecordValue 'join_profile'))))
    if ($Action -eq 'Shortcut') {
        if (-not $record -or -not (Get-RecordValue 'rollback_directory') -or -not (Get-RecordValue 'shortcut_path')) { throw 'Use -Action Install to create a new reversible shortcut installation first.' }
        if ($ShortcutPath -and $ShortcutPath -ne (Get-RecordValue 'shortcut_path')) { throw 'Use -Action Install to change shortcut location.' }
        $ShortcutPath=Get-RecordValue 'shortcut_path'
    }
    if ($makeShortcut -and -not $ShortcutPath) {
        $name='Join Moon Sweepers.lnk'
        if ($Profile -eq 'jeremy' -or (-not $ServerId -and (Get-RecordValue 'join_profile') -eq 'jeremy')) { $name='Join Jeremy'+[char]0x2019+'s Moon Sweepers.lnk' }
        $ShortcutPath=Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) $name
    }
    $migratedShortcut=$null
    $targets=@($proxy,$recordPath,$installedLauncher,$installedHelper)
    if ($makeShortcut) {
        $ShortcutPath=[IO.Path]::GetFullPath($ShortcutPath)
        if ([IO.Path]::GetExtension($ShortcutPath) -ne '.lnk' -or -not (Test-Path -LiteralPath (Split-Path -Parent $ShortcutPath) -PathType Container)) { throw 'ShortcutPath must name a .lnk file in an existing folder.' }
        $targets+=$ShortcutPath
        $oldShortcut=[string](Get-RecordValue 'shortcut_path')
        if ($oldShortcut -and $oldShortcut -ne $ShortcutPath) {
            if ([IO.Path]::GetFullPath($oldShortcut) -ne $oldShortcut -or [IO.Path]::GetExtension($oldShortcut) -ne '.lnk') { throw 'Invalid recorded shortcut.' }
            Assert-MoonRegular $oldShortcut
            if (-not (Get-RecordValue 'shortcut_sha256') -or (Get-MoonHash $oldShortcut) -ne (Get-RecordValue 'shortcut_sha256')) { throw 'Shortcut changed or missing; refusing migration.' }
            if (Test-Path -LiteralPath $ShortcutPath) { throw 'New shortcut location is occupied; refusing migration.' }
            $migratedShortcut=$oldShortcut
            $targets+=$migratedShortcut
        }
    }
    if (-not $makeShortcut -and (Get-RecordValue 'shortcut_path')) {
        $retainedShortcut=[string](Get-RecordValue 'shortcut_path')
        if ([IO.Path]::GetFullPath($retainedShortcut) -ne $retainedShortcut -or [IO.Path]::GetExtension($retainedShortcut) -ne '.lnk') { throw 'Invalid recorded shortcut.' }
        if ((Test-Path -LiteralPath $retainedShortcut) -and (Get-MoonHash $retainedShortcut) -ne (Get-RecordValue 'shortcut_sha256')) { throw 'Shortcut changed; refusing upgrade.' }
        $targets+=$retainedShortcut
    }
    if ($Action -eq 'Install') {
        if (-not (Test-Path -LiteralPath $artifact -PathType Leaf)) { throw 'Missing native/out/version.dll.' }
        $artifactHash=Get-MoonHash $artifact
        $existingHash=Get-MoonHash $proxy
        if ($existingHash -and $existingHash -ne $artifactHash -and $existingHash -ne (Get-RecordValue 'sha256')) { throw 'Foreign or changed version.dll; refusing overwrite.' }
    } elseif (-not $record -or (Get-MoonHash $proxy) -ne (Get-RecordValue 'sha256')) { throw 'Client adapter changed or is absent.' }
    $transaction=New-MoonTransaction $gameDirectory $targets
    New-MoonRecovery $gameDirectory $transaction $targets
    if ($Action -eq 'Install') {
        Copy-Item -LiteralPath $artifact -Destination $proxy -Force
        if (-not $record) { $record=[pscustomobject]@{schema=2;sha256=$artifactHash;server_id=''} }
        $record | Add-Member -NotePropertyName schema -NotePropertyValue 2 -Force
        $record.sha256=$artifactHash
        if ($playerSid) { $record | Add-Member -NotePropertyName player_sid -NotePropertyValue $playerSid -Force }
        $record | Add-Member -NotePropertyName rollback_directory -NotePropertyValue $transaction -Force
        $record.PSObject.Properties.Remove('previous_shortcut_path')
        if ($migratedShortcut) { $record | Add-Member -NotePropertyName previous_shortcut_path -NotePropertyValue $migratedShortcut }
    }
    if ($Profile -eq 'jeremy') {
        $record | Add-Member -NotePropertyName join_profile -NotePropertyValue 'jeremy' -Force
        $record | Add-Member -NotePropertyName lookup_url -NotePropertyValue 'https://moonsweepers.nocreepers.net/v1/server' -Force
        $record.server_id=''
    } elseif ($ServerId) {
        $record.server_id=$ServerId
        $record.PSObject.Properties.Remove('join_profile')
        $record.PSObject.Properties.Remove('lookup_url')
    }
    Save-Record
    if ($makeShortcut) { New-ClientShortcut } else { Install-Launcher }
    if ($migratedShortcut) { Remove-Item -LiteralPath $migratedShortcut }
    Remove-Item -LiteralPath $recoveryPath -Force
    Write-Output 'Reversible candidate installed/updated. No game was started. Use the join launcher only during the coordinated test window.'
} catch {
    if ($transaction) { Complete-Restore $transaction $targets }
    throw
} finally { $installLock.Dispose() }
if ($Launch) { & $launcherSource -GamePath $gameDirectory }