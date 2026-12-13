# Inert filesystem fixtures: no real registry edits, Steam, game, or saves.
# Windows exercises native case-insensitive paths. Unix uses one case alias
# symlink to reproduce Windows spelling without mocking discovery/path cmdlets.
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/client-transaction.ps1')
function Check($condition,$message) { if (-not $condition) { throw $message } }
$root=Join-Path ([IO.Path]::GetTempPath()) ('moon-steam-discovery-'+[Guid]::NewGuid().ToString('N'))
$steamRoot=Join-Path $root 'steam'
$caseRoot=Join-Path $root 'Steam'
$game=Join-Path $steamRoot 'steamapps/common/MoonSweepers'
$otherRoot=Join-Path $root ('Other Library '+[char]0x00e9)
$otherName='MoonSweepers '+[char]0x00e9
$otherGame=Join-Path $otherRoot ('steamapps/common/'+$otherName)
$folders=Join-Path $steamRoot 'steamapps/libraryfolders.vdf'
$manifest='"appid" "5335510" "installdir" "MoonSweepers"'
$script:DiscoverySteam=Join-Path $steamRoot 'steam.exe'
if ($env:OS -eq 'Windows_NT') { $script:DiscoverySteam=$script:DiscoverySteam.Replace('\','/') }
function Get-ItemProperty { return [pscustomobject]@{SteamExe=$script:DiscoverySteam} }
function Set-Libraries([string[]]$Paths) {
    $lines=@('"libraryfolders"','{')
    foreach ($path in $Paths) { $lines+='"path" "'+$path.Replace('\','\\')+'"' }
    $lines+='}'
    [IO.File]::WriteAllLines($folders,$lines)
}
function Assert-Discovered([string]$Label) {
    $found=Get-MoonSteamInstall
    Check ($found.steam -ceq $script:DiscoverySteam) ($Label+': registered Steam executable changed')
    Check ([StringComparer]::OrdinalIgnoreCase.Equals($found.game,$game)) ($Label+': wrong registered game')
    Write-Output ('PASS '+$Label)
}
function Assert-Ambiguous([string]$Label) {
    $message=''
    try { $null=Get-MoonSteamInstall } catch { $message=$_.Exception.Message }
    Check ($message -like 'Cannot uniquely locate the registered Steam game.*') ($Label+': expected ambiguity refusal, got '+$message)
    Write-Output ('PASS '+$Label)
}
try {
    New-Item -ItemType Directory $game,$otherGame -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $steamRoot 'steam.exe'),'INERT STEAM')
    [IO.File]::WriteAllText((Join-Path $steamRoot 'steamapps/appmanifest_5335510.acf'),$manifest)
    [IO.File]::WriteAllText((Join-Path $otherRoot 'steamapps/appmanifest_5335510.acf'),$manifest.Replace('MoonSweepers',$otherName))
    if ($env:OS -ne 'Windows_NT') { New-Item -ItemType SymbolicLink -Path $caseRoot -Target $steamRoot | Out-Null }

    Set-Libraries @($steamRoot,$steamRoot)
    Assert-Discovered 'exact duplicate library entries'
    Set-Libraries @($caseRoot)
    Assert-Discovered 'case-varied registry root and library entry'
    # A trailing separator leaves two library spellings after GetFullPath;
    # the resolved game paths must also deduplicate ignoring case.
    Set-Libraries @($caseRoot+[IO.Path]::DirectorySeparatorChar)
    Assert-Discovered 'case-varied resolved game paths with trailing separator'
    if ($env:OS -eq 'Windows_NT') {
        Set-Libraries @($caseRoot.Replace('\','/'),$caseRoot.Replace('/','\'))
        Assert-Discovered 'mixed forward/backslash library paths and forward-slash SteamExe'
    }
    Set-Libraries @($caseRoot,$otherRoot,$otherRoot)
    Assert-Ambiguous 'genuinely distinct registered installs remain rejected'
    Remove-Item -LiteralPath (Join-Path $steamRoot 'steamapps/appmanifest_5335510.acf')
    Set-Libraries @($caseRoot)
    Assert-Ambiguous 'no registered game remains rejected'
    Set-Libraries @($otherRoot)
    $found=Get-MoonSteamInstall
    Check ([StringComparer]::OrdinalIgnoreCase.Equals($found.game,$otherGame)) 'UTF8 library and appmanifest game directory were not preserved'
    Write-Output 'PASS Steam discovery fixtures only; no real player or installation tested'
} finally { if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force } }
