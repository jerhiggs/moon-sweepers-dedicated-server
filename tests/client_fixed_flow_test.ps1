# Source smoke and exact EXE-extracted payload fixtures. Inert OS/game seams; no release bypass.
$ErrorActionPreference='Stop'
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
. (Join-Path $PSScriptRoot '../installer/client-setup.ps1') -LibraryOnly
function Check($c,$m){if(-not $c){throw $m}}
Add-Type @'
using System;using System.Text;using System.Runtime.InteropServices;
public static class FixedPaths {
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern uint GetLongPathName(string p,StringBuilder b,uint n);
 public static string Canonical(string p){var b=new StringBuilder(32768);var n=GetLongPathName(p,b,32768);if(n==0||n>=32768)throw new System.ComponentModel.Win32Exception();return b.ToString();}
}
'@

$package=$script:MoonPackageRoot
$root=Join-Path $env:TEMP ("Fixed Player's "+[char]0x00e9+' '+[Guid]::NewGuid().ToString('N'))
$global:FGame=Join-Path $root 'steamapps/common/MoonSweepers'
$global:FSteam=Join-Path $root 'steam.exe'
$global:FStarted=0;$global:FArguments=''
New-Item -ItemType Directory $global:FGame -Force | Out-Null
$root=[FixedPaths]::Canonical($root)
$global:FGame=Join-Path $root 'steamapps/common/MoonSweepers'
$global:FSteam=Join-Path $root 'steam.exe'
foreach($f in @($global:FSteam,(Join-Path $global:FGame 'MoonSweepers.exe'),(Join-Path $global:FGame 'GameAssembly.dll'))){[IO.File]::WriteAllText($f,'INERT FIXTURE; NEVER EXECUTED')}
[IO.File]::WriteAllText((Join-Path $root 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
$desktop=[Environment]::GetFolderPath('DesktopDirectory')
$shortcut=Join-Path $desktop 'Join Moon Sweepers.lnk'
if(Test-Path $shortcut){throw 'Disposable runner fixture refuses preexisting desktop shortcut'}
New-Item -ItemType Directory $desktop -Force | Out-Null
$save=Join-Path $root 'SAVE.moon';$settings=Join-Path $root 'CLOUD.txt'
[IO.File]::WriteAllText($save,'newer synthetic save');[IO.File]::WriteAllText($settings,'synthetic settings')
$before=@((Get-FileHash $save).Hash,(Get-FileHash $settings).Hash)
$global:FSid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
function Get-MoonSetupIdentity {[pscustomobject]@{elevated=$false;session=1;ownerMatches=$true}}
function Get-ItemProperty {[pscustomobject]@{SteamExe=$global:FSteam}}
function Get-FileHash {
 param($LiteralPath,$Algorithm)
 if([IO.Path]::GetFileName($LiteralPath) -eq 'GameAssembly.dll'){return [pscustomobject]@{Hash='F76BD4F373CCE1A0CBFD9776AEC62C4CC3F81DB83AA64F4F889023C014744E59'}}
 Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm SHA256
}
function Get-CimInstance {
 param($ClassName,$Filter,$ErrorAction)
 if($Filter -match 'explorer'){return [pscustomobject]@{SessionId=1}}
 if($global:FStarted){return [pscustomobject]@{ExecutablePath=(Join-Path $global:FGame 'MoonSweepers.exe');ProcessId=123}}
}
function Invoke-CimMethod {[pscustomobject]@{ReturnValue=0;Sid=$global:FSid}}
function Get-Process {param($Id,$ErrorAction);[pscustomobject]@{SessionId=1;Modules=@([pscustomobject]@{FileName=(Join-Path $global:FGame 'version.dll')})}}
function New-Object {
 param([Parameter(Position=0)]$TypeName,[Parameter(Position=1)]$ArgumentList,[string]$ComObject)
 if($TypeName -eq 'Security.Principal.WindowsPrincipal'){
  $o=[pscustomobject]@{};$o | Add-Member ScriptMethod IsInRole {param($role) return $false};return $o
 }
 if($ComObject){return Microsoft.PowerShell.Utility\New-Object -ComObject $ComObject}
 if($PSBoundParameters.ContainsKey('ArgumentList')){return Microsoft.PowerShell.Utility\New-Object -TypeName $TypeName -ArgumentList $ArgumentList}
 Microsoft.PowerShell.Utility\New-Object -TypeName $TypeName
}
function Start-Process {param($FilePath,$ArgumentList);Check ($FilePath -eq $global:FSteam) 'Wrong Steam';$global:FArguments=$ArgumentList;$global:FStarted++}
function Start-Sleep {}
Add-Type @'
using System;using System.Threading;using System.Runtime.InteropServices;
public static class FixedJoinConfirm {
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern IntPtr FindWindow(string c,string title);
 [DllImport("user32.dll")]static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 public static void Yes(){new Thread(()=>{for(int i=0;i<100;i++){Thread.Sleep(100);var h=FindWindow(null,"Confirm Join");if(h!=IntPtr.Zero){PostMessage(h,0x111,(IntPtr)6,IntPtr.Zero);return;}}}){IsBackground=true}.Start();}
}
'@
$view=New-MoonSetupWindow
$record=Join-Path $global:FGame 'moon-client-install.json'
$launcher=Join-Path $global:FGame 'moon-client-launch.ps1'
try {
 $view.form.Show()
 Check ($view.server.Text -eq '90299529284046859') 'Incorrect fixed default'
 Check ($view.form.Text -match 'FIXED SERVER') 'Fixed candidate not labeled'
 $view.buttons[1].PerformClick()
 Check ($view.status.Text -match 'Reversible candidate installed') ('GUI install failed: '+$view.status.Text)
 Check ($global:FStarted -eq 0) 'Install auto-started game'
 Check (Test-Path $shortcut) 'Desktop shortcut missing'
 $link=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
 Check ($link.Arguments -match '^-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "([^"]+)" -ShowErrors$') 'Unexpected shortcut command shape'
 $shortcutLauncher=$Matches[1]
 Check ([FixedPaths]::Canonical($shortcutLauncher).Equals([FixedPaths]::Canonical($launcher),[StringComparison]::OrdinalIgnoreCase)) 'Shortcut points at another file'
 Check (-not $link.Arguments.Contains($package)) 'Shortcut depends on extraction'
 Check ($link.Arguments -notmatch '(?i)password|ticket|token') 'Credential-shaped argument'
 Check ((Get-Content $record -Raw | ConvertFrom-Json).server_id -eq '90299529284046859') 'Fixed default not persisted'
 # Matching command arguments do not authorize adopting user-modified metadata.
 $ownedBytes=[IO.File]::ReadAllBytes($shortcut)
 $ownedRecord=(Get-FileHash $record).Hash
 $edited=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
 $edited.Description='USER MODIFIED';$edited.Save()
 $editedHash=(Get-FileHash $shortcut).Hash
 $refused=$false
 try{Invoke-MoonSetup -Action Shortcut -ServerId '90299529284046859'}catch{$refused=$_.Exception.Message -match 'changed'}
 Check ($refused -and (Get-FileHash $shortcut).Hash -eq $editedHash -and (Get-FileHash $record).Hash -eq $ownedRecord) 'Modified same-path shortcut silently adopted'
 [IO.File]::WriteAllBytes($shortcut,$ownedBytes)
 # A different owned shortcut location is outside this temporary candidate's support.
 $recordBefore=(Get-FileHash $record).Hash;$linkBefore=(Get-FileHash $shortcut).Hash
 $refused=$false
 try{Invoke-MoonSetup -Action Install -ServerId '90299529284046859' -ShortcutPath (Join-Path $root 'different.lnk')}catch{$refused=$_.Exception.Message -match 'different shortcut location'}
 Check $refused 'Different owned shortcut location was not refused before changes'
 Check ((Get-FileHash $record).Hash -eq $recordBefore -and (Get-FileHash $shortcut).Hash -eq $linkBefore) 'Refusal mutated owned state'
 [FixedJoinConfirm]::Yes()
 $view.buttons[3].PerformClick()
 Check ($view.status.Text -match 'Verified registered executable') ('Explicit GUI Join failed: '+$view.status.Text)
 Check ($global:FArguments -eq '-applaunch 5335510 -moon-connect 90299529284046859') 'Wrong GUI Join target'
 Check ($global:FStarted -eq 1) 'Explicit Join count incorrect'
 $view.form.Close();$view.form.Dispose();$view=$null
 $global:FStarted=0
 # Remove extracted scripts; installed copies must remain sufficient.
 $hidden=Join-Path $root 'removed-setup'
 Move-Item -LiteralPath (Join-Path $package 'scripts') -Destination $hidden
 try {
  Check (-not (Test-Path (Join-Path $package 'scripts'))) 'Extraction scripts remain available'
  & $shortcutLauncher -GamePath $global:FGame
  Check ($global:FStarted -eq 1 -and $global:FArguments -eq '-applaunch 5335510 -moon-connect 90299529284046859') 'Persistent Join failed after extraction removed'
 } finally {Move-Item -LiteralPath $hidden -Destination (Join-Path $package 'scripts')}
 $global:FStarted=0
 Invoke-MoonSetup -Action Recover
 Invoke-MoonSetup -Action Uninstall
 Check (-not (Test-Path $shortcut) -and -not (Test-Path $launcher) -and -not (Test-Path $record)) 'Uninstall did not restore original absence'
 Check ((Get-FileHash $save).Hash -eq $before[0] -and (Get-FileHash $settings).Hash -eq $before[1]) 'Save/settings changed'
 Write-Output 'PASS FIXED SERVER form install/no-auto-start/explicit-confirmed Join/persistent desktop shortcut after package removal/recover/uninstall/sentinels. Inert hash, Steam, process and identity seams; NOT licensed joining.'
} finally {
 if($view){$view.form.Close();$view.form.Dispose()}
 if(Test-Path $shortcut){Remove-Item $shortcut -Force}
 Remove-Item $root -Recurse -Force
}
