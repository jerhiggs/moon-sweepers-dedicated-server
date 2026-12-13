# Steam/process fixtures only: verifies refusal and routing, NOT real launch/play.
$ErrorActionPreference='Stop'
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
function Check($c,$m){if(-not $c){throw $m}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('moon-launcher-test-'+[Guid]::NewGuid().ToString('N'))
$game=Join-Path $root 'steamapps/common/MoonSweepers'
New-Item -ItemType Directory $game -Force | Out-Null
$global:LSteam=Join-Path $root 'steam.exe';$global:LGame=$game
[IO.File]::WriteAllText($global:LSteam,'fixture')
[IO.File]::WriteAllText((Join-Path $root 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
foreach($n in @('MoonSweepers.exe','GameAssembly.dll','version.dll')){[IO.File]::WriteAllText((Join-Path $game $n),'fixture')}
$hash=(Get-FileHash (Join-Path $game 'version.dll')).Hash
@{schema=2;sha256=$hash;server_id='90299459733472267'} | ConvertTo-Json | Set-Content (Join-Path $game 'moon-client-install.json')
$global:LActive=$false;$global:LStarted=0;$global:LUnknown=$false;$global:LBadHash=$false
function Get-ItemProperty {return [pscustomobject]@{SteamExe=$global:LSteam}}
function Get-FileHash {
 param($LiteralPath,$Algorithm)
 if([IO.Path]::GetFileName($LiteralPath) -eq 'GameAssembly.dll'){
  $h='F76BD4F373CCE1A0CBFD9776AEC62C4CC3F81DB83AA64F4F889023C014744E59';if($global:LBadHash){$h='UNKNOWN'}
  return [pscustomobject]@{Hash=$h}
 }
 Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm SHA256
}
function Get-CimInstance {
 if($global:LActive){return [pscustomobject]@{ExecutablePath=$null;ProcessId=123}}
 if($global:LStarted){$path=Join-Path $global:LGame 'MoonSweepers.exe';if($global:LUnknown){$path=$null};return [pscustomobject]@{ExecutablePath=$path;ProcessId=123}}
}
function Start-Process {param($FilePath,$ArgumentList);Check ($FilePath -eq $global:LSteam) 'Wrong Steam executable';Check ($ArgumentList -notmatch 'password') 'Password in launch args';$global:LStarted++}
function Start-Sleep {}
function Get-Process {return [pscustomobject]@{Modules=@([pscustomobject]@{FileName=(Join-Path $global:LGame 'version.dll')})}}
$launcher=Join-Path $PSScriptRoot '../scripts/launch-client.ps1'
try {
 $lock=[IO.File]::Open((Join-Path $game '.moon-client.lock'),'OpenOrCreate','ReadWrite','None')
 try {
  $rejected=$false;try{& $launcher -GamePath $game}catch{$rejected=$true}
  Check $rejected 'Launcher ignored installation lock';Check ($global:LStarted -eq 0) 'Launched during installation'
 } finally {$lock.Dispose()}
 & $launcher -GamePath $game
 Check ($global:LStarted -eq 1) 'Fixture launch did not run'
 $global:LStarted=0;$global:LActive=$true
 $rejected=$false;try{& $launcher -GamePath $game}catch{$rejected=$true};Check $rejected 'Active unknown game accepted';Check ($global:LStarted -eq 0) 'Active game relaunched'
 $global:LActive=$false;$global:LBadHash=$true
 $rejected=$false;try{& $launcher -GamePath $game}catch{$rejected=$true};Check $rejected 'Unknown hash accepted';Check ($global:LStarted -eq 0) 'Unknown build launched'
 $global:LBadHash=$false
 $copy=Join-Path $root 'copy';Microsoft.PowerShell.Management\Copy-Item $game $copy -Recurse
 $rejected=$false;try{& $launcher -GamePath $copy}catch{$rejected=$true};Check $rejected 'Copy path accepted';Check ($global:LStarted -eq 0) 'Copied selection launched registered app'
 # Installed launcher must ignore an unrelated helper with the source filename.
 $installedLauncher=Join-Path $game 'moon-client-launch.ps1'
 Microsoft.PowerShell.Management\Copy-Item -LiteralPath $launcher -Destination $installedLauncher
 $helper=Join-Path $game 'moon-client-transaction.ps1'
 Microsoft.PowerShell.Management\Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../scripts/client-transaction.ps1') -Destination $helper
 $record=Get-Content (Join-Path $game 'moon-client-install.json') -Raw | ConvertFrom-Json
 $record | Add-Member helper_sha256 (Get-FileHash -LiteralPath $helper).Hash
 $record | ConvertTo-Json | Set-Content (Join-Path $game 'moon-client-install.json')
 [IO.File]::WriteAllText((Join-Path $game 'client-transaction.ps1'),"throw 'Unowned helper executed'")
 & $installedLauncher -GamePath $game
 Check ($global:LStarted -eq 1) 'Installed launcher did not use owned helper'
 $global:LStarted=0
 $record | Add-Member join_profile 'jeremy'
 $record | Add-Member lookup_url 'https://untrusted.invalid/v1/server'
 $record | ConvertTo-Json | Set-Content (Join-Path $game 'moon-client-install.json')
 $rejected=$false;try{& $installedLauncher -GamePath $game}catch{$rejected=$true}
 Check $rejected 'Untrusted lookup profile silently used the stored numeric ID'
 Check ($global:LStarted -eq 0) 'Untrusted profile launched Steam'
 $record.PSObject.Properties.Remove('join_profile');$record.PSObject.Properties.Remove('lookup_url')
 $record | ConvertTo-Json | Set-Content (Join-Path $game 'moon-client-install.json')
 # Record-bound Windows identity must fail closed outside the installing user's desktop.
 $record | Add-Member player_sid 'S-1-5-21-4294967294-4294967294-4294967294-1001'
 $record | ConvertTo-Json | Set-Content (Join-Path $game 'moon-client-install.json')
 $rejected=$false;try{& $installedLauncher -GamePath $game}catch{$rejected=$true}
 Check $rejected 'Installed shortcut ignored recorded player identity'
 Check ($global:LStarted -eq 0) 'Wrong-account shortcut started Steam'
 $record.PSObject.Properties.Remove('player_sid')
 $record | ConvertTo-Json | Set-Content (Join-Path $game 'moon-client-install.json')
 $global:LUnknown=$true
 $rejected=$false;try{& $launcher -GamePath $game}catch{$rejected=$true};Check $rejected 'Unknown actual launch path reported verified'
 Write-Output 'PASS launcher selected/actual path, loaded adapter, active game, unknown hash guards (fixtures only)'
}finally{Remove-Item $root -Recurse -Force}