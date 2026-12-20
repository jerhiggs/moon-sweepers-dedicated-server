# Platform-independent filesystem tests with explicit Steam/CIM fixtures.
# These do NOT launch Steam, authenticate a player, or prove Windows UI behavior.
$ErrorActionPreference='Stop'
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
function Check($condition,$message) { if (-not $condition) { throw $message } }
$root=Join-Path ([IO.Path]::GetTempPath()) ('moon-installer-test-'+[Guid]::NewGuid().ToString('N'))
$game=Join-Path $root 'steamapps/common/MoonSweepers'
$global:FixtureSteam=Join-Path $root 'steam.exe'
$global:FixtureRunning=$false
$global:FixtureFail=$null
New-Item -ItemType Directory $game -Force | Out-Null
[IO.File]::WriteAllText($global:FixtureSteam,'not Steam')
[IO.File]::WriteAllText((Join-Path $root 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
[IO.File]::WriteAllText((Join-Path $game 'MoonSweepers.exe'),'not a game')
[IO.File]::WriteAllText((Join-Path $game 'GameAssembly.dll'),'fixture only')
function Get-ItemProperty { return [pscustomobject]@{SteamExe=$global:FixtureSteam} }
function Get-CimInstance { if ($global:FixtureRunning) { return [pscustomobject]@{ExecutablePath=$null} } }
function Get-FileHash {
    param($LiteralPath,$Algorithm)
    if ([IO.Path]::GetFileName($LiteralPath) -eq 'GameAssembly.dll') { return [pscustomobject]@{Hash='f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'} }
    Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm SHA256
}
function Copy-Item {
    param($LiteralPath,$Destination,[switch]$Force)
    if ($global:FixtureFail -and $Destination -eq $global:FixtureFail) { $global:FixtureFail=$null;throw 'Injected copy failure' }
    Microsoft.PowerShell.Management\Copy-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force
}
$installer=Join-Path $PSScriptRoot '../scripts/install-client.ps1'
$dll=Join-Path $game 'version.dll';$record=Join-Path $game 'moon-client-install.json'
try {
    & $installer -GamePath $game -NoDesktopShortcut
    $installed=(Get-FileHash -LiteralPath $dll).Hash
    if ($env:OS -eq 'Windows_NT') {
        $identityRecord=Get-Content $record -Raw | ConvertFrom-Json
        Check ($identityRecord.player_sid -eq [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) 'Installer omitted the recorded Windows owner SID'
    }
    # Inject a write-time restore failure: retry must remain possible.
    function Remove-Item {
      param($LiteralPath,[switch]$Recurse,[switch]$Force)
      if ($LiteralPath -eq (Join-Path $game 'moon-client-launch.ps1')) {throw 'Injected restore failure'}
      Microsoft.PowerShell.Management\Remove-Item -LiteralPath $LiteralPath -Recurse:$Recurse -Force:$Force
    }
    $rejected=$false;try { & $installer -GamePath $game -Action Uninstall } catch {$rejected=$true}
    Check $rejected 'Restore failure not exercised'
    Check (Test-Path $record) 'Failed uninstall lost recovery record'
    Remove-Item Function:Remove-Item
    & $installer -GamePath $game -Action Uninstall
    Check (-not (Test-Path $dll)) 'Fresh install DLL remained'
    Check (-not (Test-Path $record)) 'Fresh install record remained'
    if ($env:OS -eq 'Windows_NT') {
        $shortcut=Join-Path $root 'test-join.lnk'
        & $installer -GamePath $game -ServerId '90299459733472267' -ShortcutPath $shortcut
        Check (Test-Path $shortcut) 'COM shortcut not created'
        $link=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
        Check ($link.Arguments -match 'moon-client-launch.ps1') 'Wrong shortcut target'
        & $installer -GamePath $game -Action Uninstall
        Check (-not (Test-Path $shortcut)) 'COM shortcut not restored to absence'
    }
    # Foreign DLL is untouched.
    [IO.File]::WriteAllText($dll,'foreign');$foreign=(Get-FileHash -LiteralPath $dll).Hash
    $rejected=$false;try { & $installer -GamePath $game -NoDesktopShortcut } catch { $rejected=$true }
    Check $rejected 'Foreign DLL accepted';Check ((Get-FileHash -LiteralPath $dll).Hash -eq $foreign) 'Foreign DLL modified'
    # Previous owned adapter+record are restored after upgrade.
    [IO.File]::WriteAllText($record,('{"schema":1,"sha256":"'+$foreign+'","server_id":""}'))
    $priorRecord=(Get-FileHash -LiteralPath $record).Hash
    & $installer -GamePath $game -NoDesktopShortcut
    Check ((Get-FileHash -LiteralPath $dll).Hash -eq $installed) 'Upgrade not installed'
    & $installer -GamePath $game -Action Uninstall
    Check ((Get-FileHash -LiteralPath $dll).Hash -eq $foreign) 'Old adapter not restored'
    Check ((Get-FileHash -LiteralPath $record).Hash -eq $priorRecord) 'Old record not restored'
    # Fail after DLL/record mutation, before launcher completion: full rollback.
    $global:FixtureFail=Join-Path $game 'moon-client-launch.ps1'
    $rejected=$false;try { & $installer -GamePath $game -NoDesktopShortcut } catch { $rejected=$true }
    Check $rejected 'Injected failure not observed'
    Check ((Get-FileHash -LiteralPath $dll).Hash -eq $foreign) 'Partial install lost prior DLL'
    Check ((Get-FileHash -LiteralPath $record).Hash -eq $priorRecord) 'Partial install lost prior record'
    # Unknown-path active game causes no mutation.
    $global:FixtureRunning=$true
    $rejected=$false;try { & $installer -GamePath $game -NoDesktopShortcut } catch { $rejected=$true }
    Check $rejected 'Active game allowed';Check ((Get-FileHash -LiteralPath $dll).Hash -eq $foreign) 'Active game DLL touched'
    $global:FixtureRunning=$false
    Write-Output 'PASS full installer fresh/upgrade/foreign/rollback/active guards (fixtures only)'
} finally { Remove-Item -LiteralPath $root -Recurse -Force }