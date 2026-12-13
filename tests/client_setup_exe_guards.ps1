# EXE-driven real registry/process refusals under a non-admin restricted token.
# Disposable hosted runner ONLY. Never use this against a player's Steam account.
param([string]$Exe,[string]$Fixture)
$ErrorActionPreference='Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'setup_limited_token.cs')
$steamKey='HKCU:\Software\Valve\Steam'
if(Test-Path $steamKey){throw 'Hosted guard fixture refuses an existing Steam registry key'}
$root=Join-Path $Fixture 'actual GUI Steam library'
$game=Join-Path $root 'steamapps/common/MoonSweepers'
New-Item -ItemType Directory $game -Force | Out-Null
[IO.File]::WriteAllText((Join-Path $root 'steam.exe'),'INERT STEAM FILE; NEVER EXECUTED')
Copy-Item "$env:SystemRoot\System32\ping.exe" (Join-Path $game 'MoonSweepers.exe')
[IO.File]::WriteAllText((Join-Path $game 'GameAssembly.dll'),'UNSUPPORTED INERT GAME ASSEMBLY')
[IO.File]::WriteAllText((Join-Path $root 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
$save=Join-Path $game 'newer-save-sentinel.moon'
[IO.File]::WriteAllText($save,'EXE GUI fixture: preserve this newer save')
$saveHash=(Get-FileHash $save).Hash
$gameProcess=$null;$p=$null
function Click-SetupButton([IntPtr]$Window,[string]$Caption,[string]$Expected) {
    $script:ButtonFound=[IntPtr]::Zero;$script:ButtonCaption=$Caption
    [void][SetupWindows]::EnumChildWindows($Window,{param($h,$l)
        if((Window-Text $h) -eq $script:ButtonCaption){$script:ButtonFound=$h};return $true
    },[IntPtr]::Zero)
    Check ($script:ButtonFound -ne [IntPtr]::Zero) ('Missing actual button '+$Caption)
    [void][SetupWindows]::PostMessage($script:ButtonFound,0xF5,[IntPtr]::Zero,[IntPtr]::Zero)
    $until=[DateTime]::UtcNow.AddSeconds(20);$text=''
    do {Start-Sleep -Milliseconds 150;$text=Get-ChildrenText $Window}while($text -notmatch $Expected -and [DateTime]::UtcNow -lt $until)
    Check ($text -match $Expected) ('Actual EXE guard failed: '+$Caption+' expected '+$Expected+'; observed '+$text)
}
function Wait-SetupGui {
    $until=[DateTime]::UtcNow.AddSeconds(30);$w=@()
    do {Start-Sleep -Milliseconds 200;$w=@(Get-SetupWindows | Where-Object {$_.title -match 'private candidate'})}while($w.Count -eq 0 -and [DateTime]::UtcNow -lt $until)
    Check ($w.Count -eq 1) ('Restricted-token EXE did not show exactly one GUI. Observed: '+(@(Get-SetupWindows | ForEach-Object {$_.title+': '+(Get-ChildrenText $_.handle)}) -join '; '))
    return $w[0].handle
}
try {
    # A real Explorer process owned by the runner, never an identity bypass in setup.
    if(-not (Get-Process explorer -ErrorAction SilentlyContinue)){
        Start-Process "$env:SystemRoot\explorer.exe" | Out-Null
        Start-Sleep -Seconds 2
    }
    $probe=Join-Path $Fixture 'token-probe.ps1';$probeResult=Join-Path $Fixture 'token-probe.txt'
    $probeCode=@'
param($Output)
try {
 $ErrorActionPreference='Stop'
 [IO.File]::WriteAllText($Output, 'PS entered; ')
 Add-Type -AssemblyName System.Windows.Forms
 $f=New-Object Windows.Forms.Form;$f.Dispose()
 [IO.File]::AppendAllText($Output, 'Forms constructed; ')
 $who=[Security.Principal.WindowsIdentity]::GetCurrent()
 [IO.File]::AppendAllText($Output, 'identity='+$who.Name+'; session='+(Get-Process -Id $PID).SessionId)
}catch{[IO.File]::AppendAllText($Output, ($_|Out-String));exit 1}
'@
    [IO.File]::WriteAllText($probe,$probeCode)
    $probePid=[SetupLimitedToken]::Start("$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe",('-NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File "'+$probe+'" "'+$probeResult+'"'))
    $probeProcess=Get-Process -Id $probePid
    $null=$probeProcess.Handle
    if($probeProcess.WaitForExit(15000)){Write-Output ('TOKEN PROBE EXIT '+$probeProcess.ExitCode)}else{Stop-Process -Id $probePid -Force;throw 'Token probe timed out'}
    if(Test-Path $probeResult){Write-Output ('TOKEN PROBE '+(Get-Content $probeResult -Raw))}else{Write-Output 'TOKEN PROBE never entered PowerShell'}
    # Test nested child startup independently of extraction and native bootstrap.
    $nested=Join-Path $Fixture 'nested-probe.ps1';$nestedResult=Join-Path $Fixture 'nested-probe.txt'
    $nestedCode=@'
param($Probe,$Output)
try {
 $ErrorActionPreference='Stop'
 $p=Start-Process "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList ('-NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File "'+$Probe+'" "'+$Output+'"') -PassThru -Wait -WindowStyle Hidden
 [IO.File]::AppendAllText($Output, '; nested child exit='+$p.ExitCode)
}catch{[IO.File]::AppendAllText($Output, ($_|Out-String));exit 1}
'@
    [IO.File]::WriteAllText($nested,$nestedCode)
    $nestedPid=[SetupLimitedToken]::Start("$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe",('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$nested+'" "'+$probe+'" "'+$nestedResult+'"'))
    $nestedProcess=Get-Process -Id $nestedPid
    $null=$nestedProcess.Handle
    if(-not $nestedProcess.WaitForExit(15000)){Stop-Process -Id $nestedPid -Force;throw 'Nested probe timeout'}
    if(Test-Path $nestedResult){Write-Output ('NESTED TOKEN PROBE '+(Get-Content $nestedResult -Raw))}
    $p=Get-Process -Id ([SetupLimitedToken]::Start($Exe))
    $null=$p.Handle
    $window=Wait-SetupGui
    Click-SetupButton $window 'Detect Steam' 'Steam/game discovery failed'
    New-Item $steamKey -Force | Out-Null
    New-ItemProperty $steamKey -Name SteamExe -Value ((Join-Path $root 'steam.exe').ToUpperInvariant().Replace('\','/')) -PropertyType String -Force | Out-Null
    $vdf=Join-Path $root 'steamapps/libraryfolders.vdf'
    [IO.File]::WriteAllText($vdf,('"path" "'+$root+'" "path" "'+$root.ToUpperInvariant().Replace('\','/')+'"'))
    Click-SetupButton $window 'Detect Steam' 'Registered Steam game found'
    Click-SetupButton $window 'Install + shortcut' 'Unsupported game version'
    $gameProcess=Start-Process (Join-Path $game 'MoonSweepers.exe') -ArgumentList '-t 127.0.0.1' -PassThru -WindowStyle Hidden
    Click-SetupButton $window 'Install + shortcut' 'Moon Sweepers is running'
    Stop-Process -Id $gameProcess.Id -Force;$gameProcess=$null
    $second=Join-Path $root 'second real library'
    New-Item -ItemType Directory (Join-Path $second 'steamapps/common/MoonSweepers') -Force | Out-Null
    Copy-Item (Join-Path $root 'steamapps/appmanifest_5335510.acf') (Join-Path $second 'steamapps/appmanifest_5335510.acf')
    [IO.File]::AppendAllText($vdf,(' "path" "'+$second+'"'))
    Click-SetupButton $window 'Detect Steam' 'Cannot uniquely locate'
    Remove-Item (Join-Path $second 'steamapps/appmanifest_5335510.acf')
    Remove-Item (Join-Path $root 'steamapps/appmanifest_5335510.acf')
    Click-SetupButton $window 'Detect Steam' 'Exactly one registered installation'
    Check (-not (Test-Path (Join-Path $game 'version.dll'))) 'EXE refusal modified game folder'
    Check ((Get-FileHash $save).Hash -eq $saveHash) 'Actual EXE changed synthetic save'
    [void][SetupWindows]::PostMessage($window,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
    Check ($p.WaitForExit(15000)) 'Restricted GUI did not close';Check ($p.ExitCode -eq 0) 'Restricted GUI exit failure';$p=$null
    # Current hosted account is elevated: actual EXE must refuse before discovery/mutation.
    $p=Start-Process $Exe -PassThru;$window=Wait-SetupGui
    Click-SetupButton $window 'Install + shortcut' 'Do not run this setup as administrator'
    [void][SetupWindows]::PostMessage($window,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
    Check ($p.WaitForExit(15000)) 'Elevated GUI did not close';Check ($p.ExitCode -eq 0) 'Elevated GUI exit failure';$p=$null
    Write-Output 'PASS exact EXE GUI: actual restricted normal token, real HKCU Steam missing/registered/case-duplicate/multiple/missing-game checks, unsupported assembly, live inert game-process refusal, elevated-user refusal, synthetic save unchanged'
} finally {
    if($gameProcess -and -not $gameProcess.HasExited){Stop-Process -Id $gameProcess.Id -Force}
    if($p -and -not $p.HasExited){Stop-Process -Id $p.Id -Force}
    if(Test-Path $steamKey){Remove-Item $steamKey -Recurse -Force}
}
