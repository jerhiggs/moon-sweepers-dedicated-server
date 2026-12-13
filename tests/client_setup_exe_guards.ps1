# EXE-driven real registry/process refusals under a non-admin restricted token.
# Disposable hosted runner ONLY. Never use this against a player's Steam account.
param([string]$Exe,[string]$Fixture)
$ErrorActionPreference='Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'setup_limited_token.cs')
Add-Type @'
using System;using System.Runtime.InteropServices;
public static class SetupMouse {
 [DllImport("user32.dll")]public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")]public static extern void mouse_event(uint flags,uint x,uint y,uint data,UIntPtr extra);
}
'@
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
    Check ([SetupMouse]::SetForegroundWindow($Window)) 'Could not activate exact EXE window'
    Start-Sleep -Milliseconds 150
    $r=New-Object SetupWindows+RECT
    Check ([SetupWindows]::GetWindowRect($script:ButtonFound,[ref]$r)) 'Button bounds unavailable'
    Check ([SetupMouse]::SetCursorPos([int](($r.left+$r.right)/2),[int](($r.top+$r.bottom)/2))) 'Cursor positioning failed'
    [SetupMouse]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
    [SetupMouse]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
    $until=[DateTime]::UtcNow.AddSeconds(20);$text=''
    do {Start-Sleep -Milliseconds 150;$text=Get-ChildrenText $Window}while($text -notmatch $Expected -and [DateTime]::UtcNow -lt $until)
    Check ($text -match $Expected) ('Actual EXE guard failed: '+$Caption+' expected '+$Expected+'; observed '+$text)
}
function Wait-SetupGui {
    $until=[DateTime]::UtcNow.AddSeconds(30);$w=@()
    do {Start-Sleep -Milliseconds 200;$w=@(Get-SetupWindows | Where-Object {$_.title -match 'private candidate'})}while($w.Count -eq 0 -and [DateTime]::UtcNow -lt $until)
    if($w.Count -ne 1){
        Write-Host ('GUI startup diagnostics: '+(@(Get-SetupWindows) | ForEach-Object {$_.title+' / '+(Get-ChildrenText $_.handle)}) -join '; ')
        Write-Host ('Bootstrap exited='+$p.HasExited)
        if($p.HasExited){Write-Host ('Bootstrap exit code='+$p.ExitCode)}
    }
    Check ($w.Count -eq 1) 'Restricted-token EXE did not show exactly one GUI'
    return $w[0].handle
}
try {
    # A real Explorer process owned by the runner, never an identity bypass in setup.
    if(-not (Get-Process explorer -ErrorAction SilentlyContinue)){
        Start-Process "$env:SystemRoot\explorer.exe" | Out-Null
        Start-Sleep -Seconds 2
    }
    $p=Get-Process -Id ([SetupLimitedToken]::Start($Exe));$null=$p.Handle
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





