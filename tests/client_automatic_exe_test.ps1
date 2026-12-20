# Exact EXE and actual .lnk, with ONLY inert assembly/module-observation OS shims.
# Fixed HTTPS transport, parser, GUI, identity, registry, transactions are unchanged.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'client_setup_exe_test.ps1') -LibraryOnly
. (Join-Path $PSScriptRoot 'lookup_fixture_helpers.ps1')
Add-Type -Path (Join-Path $PSScriptRoot 'setup_limited_token.cs')
$root=Join-Path $env:TEMP ('Moon Auto '+[Guid]::NewGuid().ToString('N'))
$game=Join-Path $root 'steamapps/common/MoonSweepers'
New-Item -ItemType Directory $game -Force|Out-Null
$state=$null;$p=$null;$shortcut=$null;$child=$null
$key='HKCU:\Software\Valve\Steam'
$oldModulePath=$env:PSModulePath;$oldFixture=$env:MOON_FIXTURE_ROOT
if(Test-Path $key){throw 'Refusing real Steam registration'}
$evidence=Join-Path (Split-Path $PSScriptRoot) '.private/windows-exe'
$exe=Join-Path $root 'exact-candidate.exe'
Copy-Item (Join-Path $evidence 'MoonSweepers-Client-Setup.exe') $exe
$exeHash=(Get-FileHash $exe).Hash
Add-Type @'
using System;using System.Text;using System.Runtime.InteropServices;
public static class AutoPaths {
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern uint GetLongPathName(string p,StringBuilder b,uint n);
 public static string Canonical(string p){var b=new StringBuilder(32768);var n=GetLongPathName(p,b,32768);if(n==0||n>=32768)throw new System.ComponentModel.Win32Exception();return b.ToString();}
}
'@
# Match real WMI executable paths rather than runner TEMP's 8.3 alias.
$root=[AutoPaths]::Canonical($root)
$game=Join-Path $root 'steamapps/common/MoonSweepers'
$exe=Join-Path $root 'exact-candidate.exe'
function Wait-Window([string]$Title) {
 $until=[DateTime]::UtcNow.AddSeconds(20)
 do{$windows=@(Get-SetupWindows|Where-Object {$_.title -match $Title});if($windows.Count){return $windows[0]};Start-Sleep -Milliseconds 100}while([DateTime]::UtcNow -lt $until)
 throw ('Window absent '+$Title+'; observed '+(@(Get-SetupWindows|ForEach-Object{$_.title+':'+(Get-ChildrenText $_.handle)}) -join '; '))
}
function Click([IntPtr]$Window,[string]$Caption) {
 $script:FoundButton=[IntPtr]::Zero;$script:Caption=$Caption
 [void][SetupWindows]::EnumChildWindows($Window,{param($h,$l) if((Window-Text $h) -eq $script:Caption){$script:FoundButton=$h};return $true},[IntPtr]::Zero)
 Check ($script:FoundButton -ne [IntPtr]::Zero) ('Button missing '+$Caption)
 Invoke-SetupMouse $Window $script:FoundButton
}
function Wait-Status([IntPtr]$Window,[string]$Pattern) {
 $until=[DateTime]::UtcNow.AddSeconds(20)
 do{Start-Sleep -Milliseconds 150;$text=Get-ChildrenText $Window}while($text -notmatch $Pattern -and [DateTime]::UtcNow -lt $until)
 Check ($text -match $Pattern) ('Status missing '+$Pattern+'; observed '+$text)
}
function Launches {if(Test-Path (Join-Path $root 'steam-launches.txt')){@(Get-Content (Join-Path $root 'steam-launches.txt'))}}
function Requests {if($state -and (Test-Path (Join-Path $state.root 'requests.jsonl'))){@(Get-Content (Join-Path $state.root 'requests.jsonl'))}}
function Stop-InertGame {
 Get-CimInstance Win32_Process -Filter "Name='MoonSweepers.exe'"|Where-Object {$_.ExecutablePath -eq (Join-Path $game 'MoonSweepers.exe')}|ForEach-Object{Stop-Process -Id $_.ProcessId -Force}
}
function Set-JoinMode([string]$Mode) {
 if(-not $state.process){Restart-LookupListener $state}
 if(-not $state.cert){$state.cert=Import-Certificate -FilePath (Join-Path $state.root 'cert.pem') -CertStoreLocation Cert:\LocalMachine\Root}
 if($Mode -eq 'TLS') {Remove-Item ('Cert:\LocalMachine\Root\'+$state.cert.Thumbprint) -Force;$state.cert=$null;Set-LookupMode $state 'A'}
 elseif($Mode -eq 'offline'){Stop-Process -Id $state.process.Id -Force;$state.process=$null}
 else{Set-LookupMode $state $Mode}
}
function Join-Gui([IntPtr]$Window) {
 Click $Window 'Join now...'
 $confirm=Wait-Window '^Confirm Join$'
 [void][SetupWindows]::PostMessage($confirm.handle,0x111,[IntPtr]6,[IntPtr]::Zero)
}
function Assert-Launch([string]$Id,[int]$Previous) {
 $until=[DateTime]::UtcNow.AddSeconds(15)
 do{Start-Sleep -Milliseconds 100;$lines=@(Launches)}while($lines.Count -eq $Previous -and [DateTime]::UtcNow -lt $until)
 Check ($lines.Count -eq $Previous+1 -and $lines[-1] -ceq ('-applaunch 5335510 -moon-connect '+$Id)) 'Incorrect actual Steam fixture arguments'
}
try {
 [IO.File]::WriteAllText((Join-Path $root 'fixture-marker'),'isolated')
 [IO.File]::WriteAllText((Join-Path $game 'GameAssembly.dll'),'INERT CI ASSEMBLY - NOT A LICENSED GAME')
 [IO.File]::WriteAllText((Join-Path $root 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
 $save=Join-Path $game 'newer-local-save.moon';[IO.File]::WriteAllText($save,'SYNTHETIC SAVE DO NOT CHANGE');$saveHash=(Get-FileHash $save).Hash
 Add-Type -Path (Join-Path $PSScriptRoot 'fixture_steam.cs') -OutputAssembly (Join-Path $root 'steam.exe') -OutputType ConsoleApplication
 Add-Type -TypeDefinition 'public class InertMoonGame {public static void Main(){System.Threading.Thread.Sleep(120000);}}' -OutputAssembly (Join-Path $game 'MoonSweepers.exe') -OutputType ConsoleApplication
 New-Item $key -Force|Out-Null
 New-ItemProperty $key -Name SteamExe -Value (Join-Path $root 'steam.exe') -PropertyType String|Out-Null
 $modules=Join-Path $root 'modules';$module=Join-Path $modules 'CimCmdlets';New-Item -ItemType Directory $module -Force|Out-Null
 Copy-Item (Join-Path $PSScriptRoot 'fixture-boundary.psm1') (Join-Path $module 'FixtureBoundary.psm1')
 [IO.File]::WriteAllText((Join-Path $module 'CimCmdlets.psd1'),"@{RootModule='FixtureBoundary.psm1';ModuleVersion='1.0.0';FunctionsToExport=@('Get-CimInstance','Get-FileHash','Get-Process');CmdletsToExport=@();AliasesToExport=@()}")
 $env:MOON_FIXTURE_ROOT=$root;$env:PSModulePath=$modules+';'+$oldModulePath
 # Standalone launcher parses its record before its first CIM call.
 $utility=Join-Path $modules 'Microsoft.PowerShell.Utility';New-Item -ItemType Directory $utility -Force | Out-Null
 Copy-Item (Join-Path $PSScriptRoot 'fixture-boundary.psm1') (Join-Path $utility 'FixtureBoundary.psm1')
 [IO.File]::WriteAllText((Join-Path $utility 'Microsoft.PowerShell.Utility.psd1'),"@{RootModule='FixtureBoundary.psm1';ModuleVersion='1.0.0';FunctionsToExport=@('ConvertFrom-Json','Get-CimInstance','Get-FileHash','Get-Process');CmdletsToExport=@();AliasesToExport=@()}")
 # Demonstrate boundary discovery in a genuine clean built-in Windows PowerShell.
 $preflight=Join-Path $root 'autoload.ps1'
 [IO.File]::WriteAllText($preflight,('$ErrorActionPreference=''Stop''; Add-Type -AssemblyName System.Windows.Forms; $null=Get-CimInstance Win32_Process -Filter "ProcessId=$PID"; if((Get-FileHash -LiteralPath (Join-Path $env:MOON_FIXTURE_ROOT ''steamapps/common/MoonSweepers/GameAssembly.dll'')).Hash -ne ''f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00''){throw ''Boundary shim not active''}; Write-Output ''PASS external OS-boundary shim autoload'''))
 & powershell.exe -NoLogo -NoProfile -NonInteractive -STA -ExecutionPolicy Bypass -File $preflight
 Check ($LASTEXITCODE -eq 0) 'Clean-process external shim preflight failed'
 $state=Start-LookupFixture $root
 if(-not(Get-Process explorer -ErrorAction SilentlyContinue)){Start-Process "$env:SystemRoot\explorer.exe"|Out-Null;Start-Sleep -Seconds 2}
 $priorTemp=@(Get-ChildItem $env:TEMP -Directory -Filter 'MoonSweepers-Client-*'|ForEach-Object{$_.FullName})
 $p=Get-Process -Id ([SetupLimitedToken]::Start($exe))
 $null=$p.Handle
 $window=(Wait-Window 'experimental preview').handle
 Click $window 'Install + shortcut';Wait-Status $window 'Reversible candidate installed'
 Check (@(Launches).Count -eq 0) 'Install automatically launched game'
 $recordPath=Join-Path $game 'moon-client-install.json';$record=Get-Content $recordPath -Raw -Encoding UTF8|ConvertFrom-Json
 Check ($record.join_profile -eq 'jeremy' -and -not $record.server_id) 'EXE did not persist stable profile'
 $shortcut=$record.shortcut_path
 Check ([IO.Path]::GetFileName($shortcut) -eq ('Join Jeremy'+[char]0x2019+'s Moon Sweepers.lnk')) 'Wrong actual desktop shortcut name'
 $link=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
 $parsed=[regex]::Match($link.Arguments,'^-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "([^"]+)" -ShowErrors$')
 Check $parsed.Success 'Shortcut command shape differs'
 Check ([AutoPaths]::Canonical($parsed.Groups[1].Value) -eq [AutoPaths]::Canonical((Join-Path $game 'moon-client-launch.ps1'))) 'Shortcut is not persistent'
 Click $window 'Join now...';$confirm=Wait-Window '^Confirm Join$';[void][SetupWindows]::PostMessage($confirm.handle,0x111,[IntPtr]7,[IntPtr]::Zero)
 Wait-Status $window 'Join cancelled';Check (@(Launches).Count -eq 0 -and @(Requests).Count -eq 0) 'Cancel contacted/started server'
 foreach($pair in @(@('A','90071992547422265'),@('B','90071992547464241'))) {
  Set-LookupMode $state $pair[0];$before=@(Launches).Count
  Join-Gui $window;Assert-Launch $pair[1] $before;Wait-Status $window ('joining '+$pair[1]);Stop-InertGame
 }
 $negativeModes=@('503','stale','future','wrong-app','wrong-build','wrong-id','not-ready','oversized','oversized-stream','malformed','html','redirect','timeout','slow-body','TLS','offline')
 foreach($mode in $negativeModes) {
  Set-JoinMode $mode;$before=@(Launches).Count;$requestsBefore=@(Requests).Count
  Join-Gui $window
  $expectedRequests=1;if($mode -in @('TLS','offline')){$expectedRequests=0}
  $until=[DateTime]::UtcNow.AddSeconds(15);while($expectedRequests -and @(Requests).Count -eq $requestsBefore -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 100}
  Wait-Status $window 'unavailable.*No saved server ID was used'
  Check (@(Launches).Count -eq $before -and @(Requests).Count -eq $requestsBefore+$expectedRequests) ('EXE failed closed for '+$mode)
 }
 [void][SetupWindows]::PostMessage($window,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
 Check ($p.WaitForExit(15000) -and $p.ExitCode -eq 0) 'EXE close failed';$p=$null
 Check (@(Get-ChildItem $env:TEMP -Directory -Filter 'MoonSweepers-Client-*'|Where-Object {$_.FullName -notin $priorTemp}).Count -eq 0) 'EXE extraction remains'
 Remove-Item $exe
 # ShellExecute the actual .lnk under the same restricted player, not a reconstructed launch.
 $invoke=Join-Path $root 'click-shortcut.ps1'
 $encodedShortcut=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($shortcut))
 [IO.File]::WriteAllText($invoke,('$ErrorActionPreference=''Stop''; $path=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('''+$encodedShortcut+''')); $launch=Start-Process -FilePath $path -PassThru; $launch.WaitForExit(); exit $launch.ExitCode'),[Text.Encoding]::Unicode)
 foreach($mode in @('A','B')+$negativeModes) {
  Set-JoinMode $mode;$before=@(Launches).Count;$requestsBefore=@(Requests).Count
  $child=Get-Process -Id ([SetupLimitedToken]::Start("$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe",('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$invoke+'"')))
  $null=$child.Handle
  if($mode -in @('A','B')) {
   $id='90071992547422265';if($mode -eq 'B'){$id='90071992547464241'}
   Assert-Launch $id $before
   Check ($child.WaitForExit(15000) -and $child.ExitCode -eq 0) 'Persistent shortcut did not complete';Stop-InertGame
  }else{
   $errorWindow=Wait-Window '^Moon Sweepers - Join server$'
   Check ((Get-ChildrenText $errorWindow.handle) -match 'unavailable.*No saved server ID was used') ('Shortcut unfriendly '+$mode)
   [void][SetupWindows]::PostMessage($errorWindow.handle,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
   Check ($child.WaitForExit(15000)) 'Shortcut refusal did not close'
   Check (@(Launches).Count -eq $before) ('Shortcut used stale ID for '+$mode)
  }
  $expectedRequests=1;if($mode -in @('TLS','offline')){$expectedRequests=0}
  Check (@(Requests).Count -eq $requestsBefore+$expectedRequests) ('Shortcut did not fetch afresh '+$mode)
 }
 Check ((Get-FileHash $save).Hash -eq $saveHash) 'Synthetic newer save changed'
 $requests=@(Get-Content (Join-Path $state.root 'requests.jsonl')|ForEach-Object{$_|ConvertFrom-Json})
 Check (@($requests|Where-Object{$_.credentials -or $_.ua -ne 'MoonSweepersJoin/1.0' -or $_.path -ne '/v1/server'}).Count -eq 0) 'Credential/origin/UA request violation'
 $result=[ordered]@{commit=$env:GITHUB_SHA;exe_sha256=$exeHash.ToLower();exact_exe_gui_install=$true;exe_rotation=$true;persistent_shortcut_rotation=$true;exe_deleted=$true;extraction_removed=$true;negative_modes=$negativeModes;request_count=$requests.Count;synthetic_save_unchanged=$true;mock_boundaries=@('inert GameAssembly identity','inert game adapter-module observation');native_adapter_or_multiplayer_validated=$false}
 $result|ConvertTo-Json -Depth 4|Set-Content (Join-Path $evidence 'automatic-join-result.json') -Encoding UTF8
 Write-Output ('PASS EXACT EXE AND PERSISTENT SHORTCUT '+($result|ConvertTo-Json -Compress -Depth 4))
}catch{
 Write-Output ('ORIGINAL FAILURE '+$_.Exception.Message+'; windows '+(@(Get-SetupWindows|ForEach-Object{$_.title+':'+(Get-ChildrenText $_.handle)}) -join '; '))
 throw
}finally{
 if($child -and -not $child.HasExited){& taskkill.exe /PID $child.Id /T /F|Out-Null}
 if($p -and -not $p.HasExited){& taskkill.exe /PID $p.Id /T /F|Out-Null}
 Stop-InertGame
 $env:PSModulePath=$oldModulePath;$env:MOON_FIXTURE_ROOT=$oldFixture
 Stop-LookupFixture $state
 if(Test-Path $key){Remove-Item $key -Recurse -Force}
 if($shortcut -and (Test-Path $shortcut)){Remove-Item $shortcut}
 Remove-Item $root -Recurse -Force -ErrorAction Continue
}
