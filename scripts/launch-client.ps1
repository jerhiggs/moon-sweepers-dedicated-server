param(
    [string]$GamePath=$PSScriptRoot,
    [switch]$ShowErrors
)
$ErrorActionPreference='Stop'
$launchLock=$null
try {
    $gameDirectory=(Resolve-Path -LiteralPath $GamePath).Path
    $gameExe=Join-Path $gameDirectory 'MoonSweepers.exe'
    $recordPath=Join-Path $gameDirectory 'moon-client-install.json'
    $proxy=Join-Path $gameDirectory 'version.dll'
    if (-not (Test-Path -LiteralPath $gameExe -PathType Leaf)) { throw 'MoonSweepers.exe was not found. Recreate the shortcut using the client installer.' }
    $lockPath=Join-Path $gameDirectory '.moon-client.lock'
    if ((Test-Path -LiteralPath $lockPath) -and ((Get-Item -LiteralPath $lockPath -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Refusing lock reparse point.' }
    $launchLock=[IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    if (Test-Path -LiteralPath (Join-Path $gameDirectory '.moon-client-recovery.json')) {throw 'Pending transaction; run installer -Action Recover before joining.'}
    if (-not (Test-Path -LiteralPath $recordPath -PathType Leaf)) { throw 'Install the Moon Sweepers client module first.' }
    $record=Get-Content -LiteralPath $recordPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not (Test-Path -LiteralPath $proxy -PathType Leaf) -or (Get-FileHash -LiteralPath $proxy -Algorithm SHA256).Hash -ne $record.sha256) { throw 'The installed client module changed. Update it using the client installer.' }
    $helper=Join-Path $PSScriptRoot 'client-transaction.ps1'
    if ($MyInvocation.MyCommand.Name -eq 'moon-client-launch.ps1') {
        $helper=Join-Path $gameDirectory 'moon-client-transaction.ps1'
        if (-not $record.helper_sha256 -or (Get-FileHash -LiteralPath $helper -Algorithm SHA256).Hash -ne $record.helper_sha256) { throw 'Client helper changed; reinstall the candidate.' }
    }
    . $helper
    if ($record.PSObject.Properties['player_sid']) { Assert-MoonRecordedIdentity ([string]$record.player_sid) }
    Assert-MoonClosed

    # GameAssembly.dll SHA-256 of supported builds; keep in sync with container/server/server-import.
    $supported=@{'14F711A6A3B1B7CD803A03F85CC6C6201C5B546AB9B90329533F5CB8AE2E7F13'='1.0.5 (Steam build 26317497)';'106B28AA7DEEF1054639A5F48C2C3AE9623A309E0E49631D8B5DFA29A6D5B88F'='1.0.6 (Steam build 26682829)';'F76BD4F373CCE1A0CBFD9776AEC62C4CC3F81DB83AA64F4F889023C014744E59'='1.0.7 candidate (Steam build 27085255)';'900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7'='1.1 candidate (Steam build 27483193)';'f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'='1.1.1 candidate (Steam build 27529147)'}
    if (-not $supported.ContainsKey((Get-FileHash -LiteralPath (Join-Path $gameDirectory 'GameAssembly.dll') -Algorithm SHA256).Hash)) { throw ('This module supports Moon Sweepers '+(($supported.Values | Sort-Object) -join ', ')+'. The installed game differs.') }
    $registered=Get-MoonSteamInstall
    if (-not $gameDirectory.Equals($registered.game,[StringComparison]::OrdinalIgnoreCase)) { throw 'Selected path is not the registered Steam installation. Copied-client launching is refused.' }
    # Resolve only after expensive file hashing/library discovery, immediately before launch.
    if ($record.PSObject.Properties['join_profile']) {
        if ($record.join_profile -cne 'jeremy' -or -not $record.PSObject.Properties['lookup_url'] -or $record.lookup_url -cne 'https://moonsweepers.nocreepers.net/v1/server') {throw 'Untrusted join profile. Reinstall using the verified setup.'}
        $serverId=Resolve-MoonServer
    } else { $serverId=[string]$record.server_id }
    if ($serverId -notmatch '^\d{17}$' -or (([UInt64]::Parse($serverId) -shr 52) -band 15) -notin 3,4) { throw 'Set the current server SteamID with the client installer before joining.' }
    Start-Process -FilePath $registered.steam -ArgumentList ('-applaunch 5335510 -moon-connect '+$serverId)
    $verified=$false
    for ($attempt=0;$attempt -lt 60;$attempt++) {
        Start-Sleep -Seconds 1
        $running=@(Get-CimInstance Win32_Process -Filter "Name='MoonSweepers.exe'" -ErrorAction Stop)
        if ($running.Count -gt 1) { throw 'Multiple game processes appeared; launch identity could not be verified. No process was stopped.' }
        if ($running.Count -eq 1) {
            if (-not $running[0].ExecutablePath -or $running[0].ExecutablePath -ne $gameExe) { throw 'Steam launched another/unknown game path. No process was stopped.' }
            $modules=(Get-Process -Id $running[0].ProcessId -ErrorAction Stop).Modules
            if (@($modules | Where-Object { $_.FileName -eq $proxy }).Count) { $verified=$true;break }
        }
    }
    if (-not $verified) { throw 'Steam launch requested, but the expected executable + adapter load was not verified in 60 seconds. Inspect manually; no process was stopped.' }
    Write-Output ('Verified registered executable and client adapter load; joining '+$serverId+'. World download and play still require verification.')
} catch {
    if ($ShowErrors) {
        Add-Type -AssemblyName System.Windows.Forms
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Moon Sweepers - Join server',[System.Windows.Forms.MessageBoxButtons]::OK,[System.Windows.Forms.MessageBoxIcon]::Warning) > $null
        exit 1
    }
    throw
} finally { if ($launchLock) {$launchLock.Dispose()} }