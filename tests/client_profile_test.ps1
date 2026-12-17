$ErrorActionPreference='Stop'
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
function Check($c,$m){if(-not $c){throw $m}}
$root=Join-Path ([IO.Path]::GetTempPath()) ('moon-profile-'+[Guid]::NewGuid().ToString('N'))
$game=Join-Path $root 'steamapps/common/MoonSweepers'
New-Item -ItemType Directory $game -Force|Out-Null
$global:ProfileSteam=Join-Path $root 'steam.exe'
foreach($p in @($global:ProfileSteam,(Join-Path $game 'MoonSweepers.exe'),(Join-Path $game 'GameAssembly.dll'))){[IO.File]::WriteAllText($p,'inert fixture')}
[IO.File]::WriteAllText((Join-Path $root 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
function Get-ItemProperty{[pscustomobject]@{SteamExe=$global:ProfileSteam}}
function Get-CimInstance{}
function Get-FileHash{param($LiteralPath,$Algorithm)
 if([IO.Path]::GetFileName($LiteralPath) -eq 'GameAssembly.dll'){return [pscustomobject]@{Hash='900ec63617214d282f0c6d932d75953f6b0a06b4390816268a896054ca6077c7'}}
 Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm SHA256
}
$installer=Join-Path $PSScriptRoot '../scripts/install-client.ps1'
try{
 & $installer -GamePath $game -Profile jeremy -NoDesktopShortcut
 $record=Get-Content (Join-Path $game 'moon-client-install.json') -Raw|ConvertFrom-Json
 Check ($record.join_profile -eq 'jeremy') 'Stable profile absent'
 Check ($record.lookup_url -eq 'https://moonsweepers.nocreepers.net/v1/server') 'Wrong persisted origin'
 Check (-not $record.server_id) 'Automatic mode must not retain numeric fallback'
 & $installer -GamePath $game -Action Uninstall
 Check (-not(Test-Path (Join-Path $game 'version.dll'))) 'Profile uninstall failed'
 if($env:OS -eq 'Windows_NT'){
  $old=Join-Path $root 'Join Moon Sweepers.lnk';$new=Join-Path $root ('Join Jeremy'+[char]0x2019+'s Moon Sweepers.lnk')
  & $installer -GamePath $game -ServerId '90299467260829707' -ShortcutPath $old
  $oldHash=(Get-FileHash $old).Hash;$oldRecord=(Get-FileHash (Join-Path $game 'moon-client-install.json')).Hash
  $oldBytes=[IO.File]::ReadAllBytes($old)
  # Same executable/arguments do not grant ownership of modified shortcut metadata.
  $edited=(New-Object -ComObject WScript.Shell).CreateShortcut($old)
  $edited.Description='USER MODIFIED';$edited.Save()
  $editedHash=(Get-FileHash $old).Hash
  $refused=$false;try{& $installer -GamePath $game -Action Shortcut -Profile jeremy}catch{$refused=$_.Exception.Message -match 'changed'}
  Check ($refused -and (Get-FileHash $old).Hash -eq $editedHash -and (Get-FileHash (Join-Path $game 'moon-client-install.json')).Hash -eq $oldRecord) 'Modified same-path shortcut was silently adopted'
  [IO.File]::WriteAllBytes($old,$oldBytes)
  [IO.File]::WriteAllText($new,'FOREIGN SHORTCUT')
  $refused=$false;try{& $installer -GamePath $game -Profile jeremy -ShortcutPath $new}catch{$refused=$_.Exception.Message -match 'occupied'}
  Check ($refused -and [IO.File]::ReadAllText($new) -eq 'FOREIGN SHORTCUT' -and (Get-FileHash $old).Hash -eq $oldHash) 'Foreign destination shortcut was not preserved'
  Remove-Item $new
  [IO.File]::WriteAllText($old,'CHANGED OLD SHORTCUT')
  $refused=$false;try{& $installer -GamePath $game -Profile jeremy -ShortcutPath $new}catch{$refused=$_.Exception.Message -match 'changed'}
  Check ($refused -and -not(Test-Path $new) -and [IO.File]::ReadAllText($old) -eq 'CHANGED OLD SHORTCUT') 'Changed old shortcut was not preserved'
  [IO.File]::WriteAllBytes($old,$oldBytes)
  & $installer -GamePath $game -Profile jeremy -ShortcutPath $new
  Check (-not(Test-Path $old) -and (Test-Path $new)) 'Owned old shortcut was not migrated to new profile shortcut'
  [IO.File]::WriteAllText($old,'FOREIGN REPLACEMENT')
  $refused=$false;try{& $installer -GamePath $game -Action Uninstall}catch{$refused=$_.Exception.Message -match 'occupied'}
  Check ($refused -and (Test-Path $new) -and [IO.File]::ReadAllText($old) -eq 'FOREIGN REPLACEMENT') 'Uninstall overwrote foreign replacement'
  Remove-Item $old
  & $installer -GamePath $game -Action Uninstall
  Check ((Get-FileHash $old).Hash -eq $oldHash -and -not(Test-Path $new)) 'Migration rollback did not restore both shortcut states'
  Check ((Get-FileHash (Join-Path $game 'moon-client-install.json')).Hash -eq $oldRecord) 'Migration rollback changed prior record'
  & $installer -GamePath $game -Action Uninstall
 }
 Write-Output 'PASS stable profile and reversible shortcut migration'

}finally{Remove-Item $root -Recurse -Force}
