$ErrorActionPreference='Stop'
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
function Check($c,$m) { if (-not $c) { throw $m } }
$setup=Join-Path $PSScriptRoot '../installer/client-setup.ps1'
Check (Test-Path -LiteralPath $setup) 'Missing setup UI/controller'
. $setup -LibraryOnly
function Get-MoonSetupIdentity { [pscustomobject]@{elevated=$false;session=1;ownerMatches=$true} }
Assert-MoonSetupUser
function Get-MoonSetupIdentity { [pscustomobject]@{elevated=$true;session=1;ownerMatches=$true} }
$refused=$false;try {Assert-MoonSetupUser} catch {$refused=$_.Exception.Message -match 'administrator'}
Check $refused 'Elevated administrator must be refused, not install into alternate HKCU'
Write-Output 'PASS setup normal/elevated identity boundary'
function Get-MoonSetupIdentity { [pscustomobject]@{elevated=$false;session=1;ownerMatches=$true} }
$global:SetupCalled=$null
function Get-MoonSteamInstall { [pscustomobject]@{steam='fixture-steam';game='fixture-game'} }
function Assert-MoonClosed { }
function Get-FileHash { [pscustomobject]@{Hash='f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'} }
function Invoke-MoonSetupEngine { param($Action,$GamePath,$ServerId,$ShortcutPath) $global:SetupCalled=@($Action,$GamePath,$ServerId,$ShortcutPath) }
Invoke-MoonSetup -Action Install -ServerId '90299467260829707' -ShortcutPath 'fixture-shortcut'
Check ($global:SetupCalled[0] -eq 'Install' -and $global:SetupCalled[1] -eq 'fixture-game') 'Setup did not select registered game'
Check ($global:SetupCalled[2] -eq '90299467260829707') 'Server ID not forwarded literally'
Write-Output 'PASS setup routes install without joining'
function Get-FileHash { [pscustomobject]@{Hash='UNSUPPORTED'} }
$global:SetupCalled=$null
$refused=$false;try {Invoke-MoonSetup -Action Install -ServerId '90299467260829707'} catch {$refused=$_.Exception.Message -match '1.1.1'}
Check ($refused -and $null -eq $global:SetupCalled) 'Unsupported version must refuse before engine mutation'
Invoke-MoonSetup -Action Recover
Check ($global:SetupCalled[0] -eq 'Recover') 'Recovery should remain possible after game update'
Write-Output 'PASS strict 1.1.1 install gate and recovery availability'
function Get-FileHash { [pscustomobject]@{Hash='f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'} }
foreach ($bad in @('', '90299467260829707;start calc', '123', '00000000000000000')) {
    $global:SetupCalled=$null
    $refused=$false;try {Invoke-MoonSetup -Action Install -ServerId $bad} catch {$refused=$true}
    Check ($refused -and $null -eq $global:SetupCalled) 'Bad or absent join ID accepted'
}
$global:SetupCalled=$null
$refused=$false;try {Invoke-MoonSetup -Action Launch} catch {$refused=$_.Exception.Message -match 'consent'}
Check ($refused -and $null -eq $global:SetupCalled) 'Join requires explicit consent'
Invoke-MoonSetup -Action Launch -Consent
Check ($global:SetupCalled[0] -eq 'Launch' -and -not $global:SetupCalled[2]) 'Join must use saved target without command-line credentials'
Write-Output 'PASS literal ID validation and explicit launch consent'
function Invoke-MoonSetupEngine { param($Action,$GamePath,$ServerId,$ShortcutPath,$Profile) $global:SetupCalled=@($Action,$GamePath,$ServerId,$ShortcutPath,$Profile) }
Invoke-MoonSetup -Action Install -Profile jeremy
Check ($global:SetupCalled[4] -eq 'jeremy' -and -not $global:SetupCalled[2]) 'Automatic profile must install without a numeric snapshot'
Write-Output 'PASS persistent automatic profile routing'




