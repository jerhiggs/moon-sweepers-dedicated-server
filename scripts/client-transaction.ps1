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
    if ($paths.Count -lt 4 -or $paths.Count -gt 6) { throw 'Invalid recovery target count.' }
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
# Fixed-profile discovery is data only: never execute or import remote content.
# Deliberately avoid ConvertFrom-Json: duplicate keys and date coercion vary by PS.
function ConvertFrom-MoonLookup([string]$Json,[DateTimeOffset]$Now=[DateTimeOffset]::UtcNow) {
    try {
        $utf8=[Text.UTF8Encoding]::new($false,$true)
        if ([string]::IsNullOrEmpty($Json) -or $utf8.GetByteCount($Json) -gt 4096) { throw 'Invalid lookup size.' }
        # Anchored flat JSON grammar. No escaped keys/strings, nested values, BOM,
        # non-JSON whitespace, trailing tokens or Unicode lookalike digits.
        $ws='[ \t\r\n]*'
        $primitive='(?:"[0-9TZ:+.\-]*"|true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+\-]?[0-9]+)?)'
        $member='"(?<key>[a-z_]+)"'+$ws+':'+$ws+'(?<value>'+$primitive+')'
        $pattern='\A'+$ws+'\{'+$ws+$member+'(?:'+$ws+','+$ws+$member+')*'+$ws+'\}'+$ws+'\z'
        $match=[regex]::Match($Json,$pattern,[Text.RegularExpressions.RegexOptions]::CultureInvariant,[TimeSpan]::FromMilliseconds(100))
        if (-not $match.Success -or $match.Groups['key'].Captures.Count -ne 7) { throw 'Invalid lookup object.' }
        $keys=@('schema_version','ready','server_id','app_id','build_id','observed_at','expires_at')
        $values=@{}
        for ($i=0;$i -lt 7;$i++) {
            $key=$match.Groups['key'].Captures[$i].Value
            if ($key -cnotin $keys -or $values.ContainsKey($key)) { throw 'Invalid lookup members.' }
            $values[$key]=$match.Groups['value'].Captures[$i].Value
        }
        if ($values.schema_version -cne '1' -or $values.ready -cne 'true' -or $values.app_id -cne '"5335510"' -or $values.build_id -cne '"27483193"') { throw 'Invalid lookup identity.' }
        if ($values.server_id -cnotmatch '\A"[0-9]{17}"\z') { throw 'Invalid server ID token.' }
        $server=$values.server_id.Substring(1,17)
        $id=[uint64]::Parse($server,[Globalization.CultureInfo]::InvariantCulture)
        if (($id -shr 56) -ne 1 -or (($id -shr 52) -band 15) -ne 4 -or ($id -band [uint64]4294967295) -eq 0) { throw 'Invalid anonymous Steam game server.' }
        $formats=[string[]]@("yyyy-MM-dd'T'HH:mm:ss'Z'","yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'","yyyy-MM-dd'T'HH:mm:sszzz","yyyy-MM-dd'T'HH:mm:ss.FFFFFFFzzz")
        $styles=[Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal
        $dates=@{}
        foreach ($key in @('observed_at','expires_at')) {
            $token=$values[$key]
            if ($token -cnotmatch '\A"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(?:\.[0-9]{1,7})?(?:Z|\+00:00)"\z') { throw 'Invalid UTC timestamp token.' }
            $parsed=[DateTimeOffset]::MinValue
            if (-not [DateTimeOffset]::TryParseExact($token.Substring(1,$token.Length-2),$formats,[Globalization.CultureInfo]::InvariantCulture,$styles,[ref]$parsed)) { throw 'Invalid UTC timestamp.' }
            $dates[$key]=$parsed
        }
        if ($dates.observed_at -lt $Now.AddSeconds(-120) -or $dates.observed_at -gt $Now.AddSeconds(5) -or
            $dates.expires_at -le $Now -or $dates.expires_at -le $dates.observed_at -or $dates.expires_at -gt $dates.observed_at.AddSeconds(120)) { throw 'Lookup is not fresh.' }
        return $server
    } catch {
        throw 'Jeremy''s Moon Sweepers is unavailable or its server details could not be verified. Please try again shortly. No saved server ID was used.'
    }
}

function Get-MoonLookupResponse {
    # One deadline covers headers, stream acquisition and every read. Reserve one
    # second of the ten-second contract for validation/cancellation/disposal.
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $deadlineMs=9000
    $handler=$null;$client=$null;$request=$null;$response=$null;$stream=$null;$cancel=$null
    try {
        Add-Type -AssemblyName System.Net.Http -ErrorAction Stop
        $cancel=[Threading.CancellationTokenSource]::new()
        $cancel.CancelAfter($deadlineMs)
        $wait={
            param([Threading.Tasks.Task]$Task)
            $remaining=$deadlineMs-$timer.ElapsedMilliseconds
            if ($remaining -le 0 -or -not $Task.Wait([int]$remaining) -or $timer.ElapsedMilliseconds -ge $deadlineMs) { throw 'Lookup deadline exceeded.' }
        }
        $handler=[Net.Http.HttpClientHandler]::new()
        $handler.AllowAutoRedirect=$false
        $handler.UseCookies=$false
        $handler.UseDefaultCredentials=$false
        $handler.Credentials=$null
        $handler.UseProxy=$false
        $handler.AutomaticDecompression=[Net.DecompressionMethods]::None
        $client=[Net.Http.HttpClient]::new($handler,$true)
        $client.Timeout=[TimeSpan]::FromMilliseconds($deadlineMs)
        $request=[Net.Http.HttpRequestMessage]::new([Net.Http.HttpMethod]::Get,'https://moonsweepers.nocreepers.net/v1/server')
        $request.Headers.UserAgent.ParseAdd('MoonSweepersJoin/1.0')
        $request.Headers.Accept.Add([Net.Http.Headers.MediaTypeWithQualityHeaderValue]::new('application/json'))
        $cache=[Net.Http.Headers.CacheControlHeaderValue]::new()
        $cache.NoCache=$true
        $cache.NoStore=$true
        $request.Headers.CacheControl=$cache
        $sendTask=$client.SendAsync($request,[Net.Http.HttpCompletionOption]::ResponseHeadersRead,$cancel.Token)
        & $wait $sendTask
        $response=$sendTask.GetAwaiter().GetResult()
        if ([int]$response.StatusCode -ne 200 -or $null -eq $response.Content -or $null -eq $response.Content.Headers.ContentType -or
            $response.Content.Headers.ContentType.MediaType -cne 'application/json' -or $response.Content.Headers.ContentLength -gt 4096) { throw 'Invalid lookup response.' }
        # The no-token ReadAsStreamAsync overload is required by .NET Framework
        # 4.8; its task is still bounded by Wait and client disposal on timeout.
        $streamTask=$response.Content.ReadAsStreamAsync()
        & $wait $streamTask
        $stream=$streamTask.GetAwaiter().GetResult()
        $buffer=[byte[]]::new(4097)
        $used=0
        while ($used -lt $buffer.Length) {
            $readTask=$stream.ReadAsync($buffer,$used,$buffer.Length-$used,$cancel.Token)
            & $wait $readTask
            $read=$readTask.GetAwaiter().GetResult()
            if ($read -eq 0) { break }
            $used+=$read
        }
        if ($used -gt 4096) { throw 'Lookup response is too large.' }
        $raw=([Text.UTF8Encoding]::new($false,$true)).GetString($buffer,0,$used)
        $null=ConvertFrom-MoonLookup -Json $raw
        if ($timer.ElapsedMilliseconds -ge $deadlineMs) { throw 'Lookup deadline exceeded.' }
        return $raw
    } catch {
        # Do not surface HTTP exception details, response bodies or remote HTML.
        throw 'Jeremy''s Moon Sweepers is unavailable or its server details could not be verified. Please try again shortly. No saved server ID was used.'
    } finally {
        if ($null -ne $cancel) { try { $cancel.Cancel() } catch {} }
        foreach ($resource in @($stream,$response,$request,$client,$handler,$cancel)) {
            if ($null -ne $resource) { try { $resource.Dispose() } catch {} }
        }
        $timer.Stop()
    }
}

function Resolve-MoonServer {
    try {
        # Always fetch again, then independently recheck freshness at point of use.
        $json=Get-MoonLookupResponse
        return ConvertFrom-MoonLookup -Json $json
    } catch {
        throw 'Jeremy''s Moon Sweepers is unavailable or its server details could not be verified. Please try again shortly. No saved server ID was used.'
    }
}
