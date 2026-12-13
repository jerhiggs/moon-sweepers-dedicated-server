$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/client-transaction.ps1')
function Check($c,$m){if(-not $c){throw $m}}
$global:IdentityFixture=[pscustomobject]@{sid='S-1-5-21-1000';elevated=$false;session=1;ownerMatches=$true}
function Get-MoonPlayerIdentity { return $global:IdentityFixture }
Assert-MoonRecordedIdentity 'S-1-5-21-1000'
foreach($kind in @('other-user','elevated','service','wrong-desktop')) {
    $global:IdentityFixture=[pscustomobject]@{sid='S-1-5-21-1000';elevated=$false;session=1;ownerMatches=$true}
    switch($kind){
        'other-user' {$global:IdentityFixture.sid='S-1-5-21-2000'}
        'elevated' {$global:IdentityFixture.elevated=$true}
        'service' {$global:IdentityFixture.session=0}
        'wrong-desktop' {$global:IdentityFixture.ownerMatches=$false}
    }
    $refused=$false;try{Assert-MoonRecordedIdentity 'S-1-5-21-1000'}catch{$refused=$true}
    Check $refused ('Identity guard accepted '+$kind)
}
Write-Output 'PASS recorded player SID / elevation / session / desktop boundaries (identity fixtures)'
function Get-CimInstance { @([pscustomobject]@{SessionId=1;ProcessId=1},[pscustomobject]@{SessionId=1;ProcessId=2}) }
$global:OwnerFailure=$false
function Invoke-CimMethod {
 param($InputObject,$MethodName)
 if($global:OwnerFailure -and $InputObject.ProcessId -eq 2){return [pscustomobject]@{ReturnValue=2;Sid=$null}}
 return [pscustomobject]@{ReturnValue=0;Sid='S-1-5-21-1000'}
}
Check (@(Get-MoonDesktopOwners 1).Count -eq 2) 'Desktop owner enumeration lost a process'
$global:OwnerFailure=$true
$refused=$false;try{Get-MoonDesktopOwners 1}catch{$refused=$true}
Check $refused 'Partial owner-lookup failure accepted alongside a successful owner'
Write-Output 'PASS partial desktop owner lookup fails closed'

