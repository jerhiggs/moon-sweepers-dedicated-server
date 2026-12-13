# Controller + transaction engine; inert game/hash/Steam/identity fixtures, real Windows COM.
$ErrorActionPreference='Stop'
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
. (Join-Path $PSScriptRoot '../installer/client-setup.ps1') -LibraryOnly
function Check($c,$m){if(-not $c){throw $m}}
Add-Type @'
using System;using System.Text;using System.Runtime.InteropServices;
public static class FlowPaths {
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern uint GetLongPathName(string p,StringBuilder b,uint n);
 public static string Canonical(string p){var b=new StringBuilder(32768);var n=GetLongPathName(p,b,32768);if(n==0||n>=32768)throw new System.ComponentModel.Win32Exception();return b.ToString();}
}
'@

function Refuses([scriptblock]$action,[string]$match) {
    $caught=$false;try{& $action}catch{$caught=$_.Exception.Message -match $match}
    Check $caught ('Expected refusal: '+$match)
}
$root=Join-Path $env:TEMP ("Moon Player's "+[char]0x00e9+' '+[Guid]::NewGuid().ToString('N'))
$global:SetupSteam=Join-Path $root 'steam.exe'
$global:SetupActive=$false;$global:SetupSupported=$true;$global:SetupSteamMissing=$false;$global:SetupCopyFail=$false
$game=Join-Path $root 'steamapps/common/MoonSweepers'
New-Item -ItemType Directory $game -Force | Out-Null
$root=[FlowPaths]::Canonical($root)
$game=Join-Path $root 'steamapps/common/MoonSweepers'
$global:SetupSteam=Join-Path $root 'steam.exe'
[IO.File]::WriteAllText($global:SetupSteam,'INERT STEAM FIXTURE')
[IO.File]::WriteAllText((Join-Path $game 'MoonSweepers.exe'),'INERT GAME FIXTURE')
[IO.File]::WriteAllText((Join-Path $game 'GameAssembly.dll'),'INERT ASSEMBLY FIXTURE')
$acf=Join-Path $root 'steamapps/appmanifest_5335510.acf'
[IO.File]::WriteAllText($acf,'"appid" "5335510" "installdir" "MoonSweepers"')
$save=Join-Path $game 'newer-save-sentinel.moon';$cloud=Join-Path $root 'cloud-settings-sentinel.txt'
[IO.File]::WriteAllText($save,'synthetic newer save - never alter')
[IO.File]::WriteAllText($cloud,'synthetic cloud configuration - never alter')
$sentinels=@((Get-FileHash $save).Hash,(Get-FileHash $cloud).Hash)
function Get-MoonSetupIdentity { [pscustomobject]@{elevated=$false;session=1;ownerMatches=$true} }
function Get-ItemProperty { if($global:SetupSteamMissing){throw 'No registered Steam executable'};[pscustomobject]@{SteamExe=$global:SetupSteam} }
function Get-CimInstance { if($global:SetupActive){[pscustomobject]@{ExecutablePath=$null}} }
function Get-FileHash {
    param($LiteralPath,$Algorithm)
    if([IO.Path]::GetFileName($LiteralPath) -eq 'GameAssembly.dll') {
        $hash='UNSUPPORTED';if($global:SetupSupported){$hash='F76BD4F373CCE1A0CBFD9776AEC62C4CC3F81DB83AA64F4F889023C014744E59'}
        return [pscustomobject]@{Hash=$hash}
    }
    Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm SHA256
}
function Copy-Item {
    param($LiteralPath,$Destination,[switch]$Force)
    if($global:SetupCopyFail -and [IO.Path]::GetFileName($Destination) -eq 'moon-client-launch.ps1'){$global:SetupCopyFail=$false;throw 'INJECTED copy failure'}
    Microsoft.PowerShell.Management\Copy-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force
}
$shortcut=Join-Path $root "Join Player's space.lnk"
$dll=Join-Path $game 'version.dll';$record=Join-Path $game 'moon-client-install.json'
$server='90299467260829707';$other='90299459733472267'
try {
    $global:SetupSteamMissing=$true;Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'Steam/game discovery failed';$global:SetupSteamMissing=$false
    $global:SetupSupported=$false;Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'Unsupported game version';$global:SetupSupported=$true
    $global:SetupActive=$true;Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'running';$global:SetupActive=$false
    Check (-not (Test-Path $dll)) 'Refusal wrote adapter'
    $global:SetupSteam=$global:SetupSteam.ToUpperInvariant().Replace('\','/')
    $vdf=Join-Path $root 'steamapps/libraryfolders.vdf'
    [IO.File]::WriteAllText($vdf,('"path" "'+$root+'" "path" "'+$root.ToUpperInvariant().Replace('\','/')+'"'))
    Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut
    Check (Test-Path $shortcut) 'Controller failed to create real COM shortcut'
    $link=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
    Check ($link.Arguments -match '^-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "([^"]+)" -ShowErrors$') 'Unexpected shortcut command shape'
    $linkLauncher=$Matches[1]
    Check ([FlowPaths]::Canonical($linkLauncher).Equals([FlowPaths]::Canonical((Join-Path $game 'moon-client-launch.ps1')),[StringComparison]::OrdinalIgnoreCase)) 'Shortcut points at another file'
    Check (-not $link.Arguments.Contains($script:MoonPackageRoot)) 'Shortcut depends on extracted package'
    Check ($link.Arguments -notmatch '(?i)password|token|ticket') 'Credential-shaped shortcut argument'
    Invoke-MoonSetup -Action Shortcut -ServerId $other -ShortcutPath $shortcut
    Check ((Get-Content $record -Raw | ConvertFrom-Json).server_id -eq $other) 'Editable target not persisted'
    $beforeRecord=(Get-FileHash $record).Hash;$beforeDll=(Get-FileHash $dll).Hash;$beforeLink=(Get-FileHash $shortcut).Hash
    $lock=[IO.File]::Open((Join-Path $game '.moon-client.lock'),'Open','ReadWrite','None')
    try{Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'process|being used|another'}finally{$lock.Dispose()}
    $global:SetupCopyFail=$true;Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'INJECTED'
    Check ((Get-FileHash $record).Hash -eq $beforeRecord -and (Get-FileHash $dll).Hash -eq $beforeDll -and (Get-FileHash $shortcut).Hash -eq $beforeLink) 'Caught failure lost original ownership/shortcut'
    function New-Object {param($ComObject) throw 'INJECTED shortcut failure'}
    Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'INJECTED shortcut failure'
    Remove-Item Function:New-Object
    Check ((Get-FileHash $record).Hash -eq $beforeRecord -and (Get-FileHash $shortcut).Hash -eq $beforeLink) 'Shortcut failure lost previous state'
    Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut
    Invoke-MoonSetup -Action Uninstall
    Check ((Get-FileHash $record).Hash -eq $beforeRecord -and (Get-FileHash $shortcut).Hash -eq $beforeLink) 'Upgrade uninstall did not restore exact prior version'
    Invoke-MoonSetup -Action Recover
    Invoke-MoonSetup -Action Uninstall
    Check (-not (Test-Path $dll) -and -not (Test-Path $record) -and -not (Test-Path $shortcut)) 'Fresh uninstall did not restore absence'
    [IO.File]::WriteAllText($dll,'FOREIGN');$foreign=(Get-FileHash $dll).Hash
    Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'Foreign'
    Check ((Get-FileHash $dll).Hash -eq $foreign) 'Foreign DLL overwritten'
    Remove-Item $dll
    Rename-Item (Join-Path $game 'MoonSweepers.exe') 'missing.exe'
    Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'MoonSweepers.exe'
    Rename-Item (Join-Path $game 'missing.exe') 'MoonSweepers.exe'
    $second=Join-Path $root 'second real library'
    New-Item -ItemType Directory (Join-Path $second 'steamapps/common/MoonSweepers') -Force | Out-Null
    Microsoft.PowerShell.Management\Copy-Item -LiteralPath $acf -Destination (Join-Path $second 'steamapps/appmanifest_5335510.acf')
    [IO.File]::AppendAllText($vdf,(' "path" "'+$second+'"'))
    Refuses {Invoke-MoonSetup -Action Install -ServerId $server -ShortcutPath $shortcut} 'uniquely'
    Check ((Get-FileHash $save).Hash -eq $sentinels[0] -and (Get-FileHash $cloud).Hash -eq $sentinels[1]) 'Synthetic newer save/cloud sentinels changed'
    Write-Output 'PASS setup controller: Unicode/space/apostrophe, mixed-case/slash library, actual COM shortcut, changed target, lock, upgrade, rollback, recovery, uninstall, missing/unsupported/running/foreign/multiple guards; synthetic saves/settings unchanged'
} finally {Microsoft.PowerShell.Management\Remove-Item $root -Recurse -Force}
