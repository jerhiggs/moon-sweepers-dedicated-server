# TEST ONLY: OS boundaries for an inert game, never included in the EXE payload.
# Real CIM identity, registry, transport, transactions, Steam process and shortcut.
$script:RealCim=Import-Module (Join-Path $PSHOME 'Modules/CimCmdlets/CimCmdlets.psd1') -PassThru
$script:RealUtility=Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Utility/Microsoft.PowerShell.Utility.psd1') -PassThru
$script:RealManagement=Import-Module (Join-Path $PSHOME 'Modules/Microsoft.PowerShell.Management/Microsoft.PowerShell.Management.psd1') -PassThru
$script:Cim=$script:RealCim.ExportedCmdlets['Get-CimInstance']
$script:Json=$script:RealUtility.ExportedCmdlets['ConvertFrom-Json']
$script:Hash=$script:RealUtility.ExportedCmdlets['Get-FileHash']
if(-not $script:Hash){$script:Hash=$script:RealUtility.ExportedFunctions['Get-FileHash']}
$script:Process=$script:RealManagement.ExportedCmdlets['Get-Process']
$script:Root=$env:MOON_FIXTURE_ROOT
if(-not $script:Root -or -not [IO.File]::Exists((Join-Path $script:Root 'fixture-marker'))){throw 'Missing explicit isolated fixture root'}
[IO.File]::AppendAllText((Join-Path $script:Root 'module-loaded.txt'),([string]$PID+"`n"))
function Get-CimInstance {
 [CmdletBinding()]param([string]$ClassName,[string]$Filter)
 & $script:Cim @PSBoundParameters
}
function Get-FileHash {
 [CmdletBinding()]param([Parameter(Position=0)][string]$LiteralPath,[string]$Algorithm='SHA256')
 $assembly=Join-Path $script:Root 'steamapps/common/MoonSweepers/GameAssembly.dll'
 if([IO.Path]::GetFullPath($LiteralPath) -eq [IO.Path]::GetFullPath($assembly)) {
  if([IO.File]::ReadAllText($assembly) -cne 'INERT CI ASSEMBLY - NOT A LICENSED GAME'){throw 'Fixture assembly changed'}
  return [pscustomobject]@{Hash='F76BD4F373CCE1A0CBFD9776AEC62C4CC3F81DB83AA64F4F889023C014744E59'}
 }
 & $script:Hash -LiteralPath $LiteralPath -Algorithm $Algorithm
}
function Get-Process {
 [CmdletBinding()]param([int[]]$Id,[Parameter(Position=0)][string[]]$Name)
 $items=@(& $script:Process @PSBoundParameters)
 foreach($p in $items) {
  $expected=Join-Path $script:Root 'steamapps/common/MoonSweepers/MoonSweepers.exe'
  if($Id -and $p.ProcessName -eq 'MoonSweepers' -and $p.MainModule.FileName -eq $expected) {
   # Simulated adapter observation only. Never claim native adapter/game validation.
   [pscustomobject]@{Modules=@([pscustomobject]@{FileName=(Join-Path (Split-Path $expected) 'version.dll')})}
  }else{$p}
 }
}
function ConvertFrom-Json {
 [CmdletBinding()]param([Parameter(ValueFromPipeline=$true)][string]$InputObject)
 process { & $script:Json -InputObject $InputObject }
}
Export-ModuleMember -Function Get-CimInstance,Get-FileHash,Get-Process,ConvertFrom-Json

