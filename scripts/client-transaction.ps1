# Filesystem-only transactional backup/restore helpers. No game or Steam calls.
Set-StrictMode -Version 2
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
function Restore-MoonTransaction([string]$Directory,[string[]]$AllowedPaths) {
    Assert-MoonRegular $Directory
    $manifest=Get-Content -LiteralPath (Join-Path $Directory 'manifest.json') -Raw | ConvertFrom-Json
    # Validate ALL source bytes and target scope before restoring ANY target.
    $allowed=@($AllowedPaths | ForEach-Object { [IO.Path]::GetFullPath($_) })
    foreach ($entry in $manifest.entries) {
        if ([IO.Path]::GetFullPath($entry.path) -notin $allowed) { throw 'Out-of-scope restore target.' }
        Assert-MoonRegular $entry.path
        if ($entry.backup -notmatch '^\d+\.bin$') { throw 'Invalid backup member.' }
        if ($entry.exists -and (Get-MoonHash (Join-Path $Directory $entry.backup)) -ne $entry.sha256) { throw 'Backup checksum mismatch; nothing restored.' }
    }
    # Retain ownership/recovery identity until every other target is restored.
    foreach ($entry in ($manifest.entries | Sort-Object { [IO.Path]::GetFileName($_.path) -eq 'moon-client-install.json' })) {
        if ($entry.exists) { Copy-Item -LiteralPath (Join-Path $Directory $entry.backup) -Destination $entry.path -Force }
        elseif (Test-Path -LiteralPath $entry.path) { Remove-Item -LiteralPath $entry.path }
    }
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
    $libraries=@($root)
    $folders=Join-Path $root 'steamapps\libraryfolders.vdf'
    if (Test-Path -LiteralPath $folders) {
        $text=Get-Content -LiteralPath $folders -Raw
        foreach ($m in [regex]::Matches($text,'"path"\s+"([^"\r\n]+)"')) { $libraries+= $m.Groups[1].Value.Replace('\\','\') }
    }
    $games=@()
    foreach ($library in ($libraries | Select-Object -Unique)) {
        $manifest=Join-Path $library 'steamapps\appmanifest_5335510.acf'
        if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
        $text=Get-Content -LiteralPath $manifest -Raw
        if ($text -notmatch '"appid"\s+"5335510"') { throw 'Invalid Steam app manifest.' }
        $match=[regex]::Match($text,'"installdir"\s+"([^"\r\n]+)"')
        if (-not $match.Success -or $match.Groups[1].Value -match '[\\/:]' -or $match.Groups[1].Value -in @('.','..')) { throw 'Invalid Steam install directory.' }
        $games+= (Resolve-Path -LiteralPath (Join-Path $library ('steamapps\common\'+$match.Groups[1].Value))).Path
    }
    $games=@($games | Select-Object -Unique)
    if ($games.Count -ne 1) { throw 'Cannot uniquely locate the registered Steam game. Do not launch a copied game path.' }
    return [pscustomobject]@{steam=$steam;game=$games[0]}
}
