# Filesystem-only transactional backup/restore helpers. No game or Steam calls.
Set-StrictMode -Version 2
function Get-MoonDesktopOwners([int]$Session) {
    Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Where-Object {$_.SessionId -eq $Session} | ForEach-Object {
        $owner=Invoke-CimMethod -InputObject $_ -MethodName GetOwnerSid -ErrorAction Stop
        if ($owner.ReturnValue -ne 0 -or -not $owner.Sid -or $owner.Sid -notmatch '^S-\d-(\d+-)*\d+$') {
            throw 'Cannot verify every desktop owner. Open setup from the player desktop; no identity was assumed.'
        }
        $owner.Sid
    }
}
function Get-MoonPlayerIdentity {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $principal=New-Object Security.Principal.WindowsPrincipal($identity)
    $session=(Get-Process -Id $PID).SessionId
    $owners=@(Get-MoonDesktopOwners $session)
    return [pscustomobject]@{sid=$identity.User.Value;elevated=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator);session=$session;ownerMatches=($owners.Count -gt 0 -and @($owners | Where-Object {$_ -ne $identity.User.Value}).Count -eq 0)}
}
function Assert-MoonRecordedIdentity([string]$OwnerSid) {
    $who=Get-MoonPlayerIdentity
    if ($who.sid -ne $OwnerSid -or $who.elevated -or $who.session -eq 0 -or -not $who.ownerMatches) {
        throw 'Join from the installing player''s normal Windows desktop, not as administrator, another account, or a service. No game was started.'
    }
}

function Get-MoonHash([string]$Path) {
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
    return $null
}
function Assert-MoonRegular([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $item=Get-Item -LiteralPath $Path -Force
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw ('Refusing reparse point: '+$Path) }
    }
}
function New-MoonTransaction([string]$GameDirectory,[string[]]$Paths) {
    $base=Join-Path $GameDirectory '.moon-client-backups'
    Assert-MoonRegular $base
    $directory=Join-Path $base ([Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $entries=@()
    foreach ($path in ($Paths | Select-Object -Unique)) {
        Assert-MoonRegular $path
        if ((Test-Path -LiteralPath $path) -and -not (Test-Path -LiteralPath $path -PathType Leaf)) { throw ('Not a file: '+$path) }
        $hash=Get-MoonHash $path
        $name=([string]$entries.Count)+'.bin'
        if ($hash) { Copy-Item -LiteralPath $path -Destination (Join-Path $directory $name) }
        $entries+= [pscustomobject]@{path=[IO.Path]::GetFullPath($path);exists=[bool]$hash;sha256=$hash;backup=$name}
    }
    $manifest=[pscustomobject]@{schema=1;entries=@($entries)}
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $directory 'manifest.json') -Encoding UTF8
    return $directory
}
function Get-MoonTransactionManifest([string]$Directory,[string[]]$AllowedPaths) {
    Assert-MoonRegular $Directory
    $manifestPath=Join-Path $Directory 'manifest.json'
    Assert-MoonRegular $manifestPath
    $manifest=Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    # Validate ALL source bytes and target scope before restoring ANY target.
    $allowed=@($AllowedPaths | ForEach-Object { [IO.Path]::GetFullPath($_) })
    if ($manifest.schema -ne 1 -or @($manifest.entries).Count -ne $allowed.Count -or @($allowed | Select-Object -Unique).Count -ne $allowed.Count) { throw 'Invalid transaction manifest scope.' }
    $seen=@()
    foreach ($entry in $manifest.entries) {
        if ($entry.path -in $seen -or $entry.exists -isnot [bool] -or ($entry.exists -and $entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$') -or (-not $entry.exists -and $entry.sha256)) { throw 'Invalid transaction entry.' }
        $seen+=$entry.path
        if ([IO.Path]::GetFullPath($entry.path) -notin $allowed) { throw 'Out-of-scope restore target.' }
        Assert-MoonRegular $entry.path
        if ($entry.backup -notmatch '^\d+\.bin$') { throw 'Invalid backup member.' }
        Assert-MoonRegular (Join-Path $Directory $entry.backup)
        if ($entry.exists -and (Get-MoonHash (Join-Path $Directory $entry.backup)) -ne $entry.sha256) { throw 'Backup checksum mismatch; nothing restored.' }
    }
    return $manifest
}
function Restore-MoonTransaction([string]$Directory,[string[]]$AllowedPaths) {
    $manifest=Get-MoonTransactionManifest $Directory $AllowedPaths
    # Retain ownership/recovery identity until every other target is restored.
    foreach ($entry in ($manifest.entries | Sort-Object { [IO.Path]::GetFileName($_.path) -eq 'moon-client-install.json' })) {
        if ($entry.exists) { Copy-Item -LiteralPath (Join-Path $Directory $entry.backup) -Destination $entry.path -Force }
        elseif (Test-Path -LiteralPath $entry.path) { Remove-Item -LiteralPath $entry.path }
    }
}
# Publish a flushed write-ahead identity BEFORE any target mutation. A process
# exit cannot expose a partially written journal: publication is a same-dir move.
# Backups remain immutable; their manifest digest binds the pending transaction.
function New-MoonRecovery([string]$GameDirectory,[string]$Directory,[string[]]$Paths) {
    $manifest=Get-MoonTransactionManifest $Directory $Paths
    $manifestPath=Join-Path $Directory 'manifest.json'
    $files=@($manifestPath)
    foreach ($entry in $manifest.entries) { if ($entry.exists) { $files+=Join-Path $Directory $entry.backup } }
    foreach ($file in $files) {
        $stream=[IO.File]::Open($file,'Open','ReadWrite','None')
        try { $stream.Flush($true) } finally { $stream.Dispose() }
    }
    $journal=Join-Path $GameDirectory '.moon-client-recovery.json'
    Assert-MoonRegular $journal
    if (Test-Path -LiteralPath $journal) { throw 'Pending transaction already exists.' }
    $data=@{schema=2;game_directory=$GameDirectory;directory=$Directory;paths=@($Paths);manifest_sha256=(Get-MoonHash $manifestPath)}
    $temporary=Join-Path $GameDirectory ('.moon-client-recovery-'+[Guid]::NewGuid().ToString('N')+'.tmp')
    try {
        $bytes=[Text.Encoding]::UTF8.GetBytes(($data | ConvertTo-Json -Depth 8))
        $stream=[IO.File]::Open($temporary,'CreateNew','Write','None')
        try { $stream.Write($bytes,0,$bytes.Length);$stream.Flush($true) } finally { $stream.Dispose() }
        Move-Item -LiteralPath $temporary -Destination $journal
    } finally { if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force } }
}
function Read-MoonRecovery([string]$GameDirectory) {
    $journal=Join-Path $GameDirectory '.moon-client-recovery.json'
    Assert-MoonRegular $journal
    $pending=Get-Content -LiteralPath $journal -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($pending.schema -ne 2 -or $pending.game_directory -ne $GameDirectory -or $pending.manifest_sha256 -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Invalid recovery identity.' }
    $base=[IO.Path]::GetFullPath((Join-Path $GameDirectory '.moon-client-backups'))
    Assert-MoonRegular $base
    $directory=[IO.Path]::GetFullPath($pending.directory)
    if ([IO.Path]::GetDirectoryName($directory) -ne $base -or [IO.Path]::GetFileName($directory) -notmatch '^[a-f0-9]{32}$') { throw 'Invalid recovery directory.' }
    Assert-MoonRegular $directory
    $manifestPath=Join-Path $directory 'manifest.json'
    Assert-MoonRegular $manifestPath
    if ((Get-MoonHash $manifestPath) -ne $pending.manifest_sha256) { throw 'Recovery manifest checksum mismatch; nothing restored.' }
    $required=@('version.dll','moon-client-install.json','moon-client-launch.ps1','moon-client-transaction.ps1') | ForEach-Object { Join-Path $GameDirectory $_ }
    $paths=@($pending.paths)
    if ($paths.Count -lt 4 -or $paths.Count -gt 5) { throw 'Invalid recovery target count.' }
    foreach ($target in $required) { if ($target -notin $paths) { throw 'Missing recovery target.' } }
    foreach ($target in $paths) {
        if ([IO.Path]::GetFullPath($target) -ne $target -or ($target -notin $required -and [IO.Path]::GetExtension($target) -ne '.lnk')) { throw 'Invalid recovery target.' }
    }
    $null=Get-MoonTransactionManifest $directory $paths
    return $pending
}
function Assert-MoonClosed {
    # Any matching process (including unknown path) blocks mutation and relaunch.
    $processes=@(Get-CimInstance Win32_Process -Filter "Name='MoonSweepers.exe'" -ErrorAction Stop)
    if ($processes.Count) { throw 'Moon Sweepers is running. Close it naturally before installing, uninstalling, or joining.' }
}
function Get-MoonSteamInstall {
    $steam=(Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -ErrorAction Stop).SteamExe
    if (-not $steam -or -not (Test-Path -LiteralPath $steam -PathType Leaf)) { throw 'No registered Steam executable.' }
    $root=Split-Path -Parent $steam
    # Windows paths can differ in case and slash style across registry/VDF.
    $libraries=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [void]$libraries.Add([IO.Path]::GetFullPath($root))
    $folders=Join-Path $root 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $folders) {
        $text=Get-Content -LiteralPath $folders -Raw -Encoding UTF8
        foreach ($m in [regex]::Matches($text,'"path"\s+"([^"\r\n]+)"')) { [void]$libraries.Add([IO.Path]::GetFullPath($m.Groups[1].Value.Replace('\\','\'))) }
    }
    $games=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($library in $libraries) {
        $manifest=Join-Path $library 'steamapps\appmanifest_5335510.acf'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
        $text=Get-Content -LiteralPath $manifest -Raw -Encoding UTF8
        if ($text -notmatch '"appid"\s+"5335510"') { throw 'Invalid Steam app manifest.' }
        $match=[regex]::Match($text,'"installdir"\s+"([^"\r\n]+)"')
        if (-not $match.Success -or $match.Groups[1].Value -match '[\\/:]' -or $match.Groups[1].Value -in @('.','..')) { throw 'Invalid Steam install directory.' }
        [void]$games.Add((Resolve-Path -LiteralPath (Join-Path $library ('steamapps\common\'+$match.Groups[1].Value))).Path)
    }
    if ($games.Count -ne 1) { throw 'Cannot uniquely locate the registered Steam game. Do not launch a copied game path.' }
    return [pscustomobject]@{steam=$steam;game=@($games)[0]}
}