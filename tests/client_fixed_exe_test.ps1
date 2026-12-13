# Exact release EXE + actual desktop .lnk. OS shims only for inert assembly/module observation.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'client_setup_exe_test.ps1') -LibraryOnly
Add-Type -Path (Join-Path $PSScriptRoot 'setup_limited_token.cs')
Add-Type @'
using System;using System.Runtime.InteropServices;
public static class FixedMouse {
 [DllImport("user32.dll")]public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")]public static extern void mouse_event(uint f,uint x,uint y,uint d,UIntPtr e);
}
'@
$root=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('MoonFixedFixture-'+[Guid]::NewGuid().ToString('N'))
$game=Join-Path $root 'steamapps/common/MoonSweepers'
New-Item -ItemType Directory $game -Force | Out-Null
$evidence=Join-Path (Split-Path $PSScriptRoot) '.private/windows-exe'
$sourceExe=Join-Path $evidence 'MoonSweepers-FixedServer-Setup.exe'
$exe=Join-Path $root 'exact-candidate.exe';Copy-Item $sourceExe $exe
$exeHash=(Get-FileHash $exe).Hash
$key='HKCU:\Software\Valve\Steam';$p=$null;$shortcut=$null;$child=$null
$oldModulePath=$env:PSModulePath;$oldFixture=$env:MOON_FIXTURE_ROOT
if(Test-Path $key){throw 'Refusing existing real Steam registry'}
$expected='90299526920311819'
function Wait-Window([string]$Title) {
 $until=[DateTime]::UtcNow.AddSeconds(25)
 do{$ws=@(Get-SetupWindows | Where-Object {$_.title -match $Title});if($ws.Count -eq 1){return $ws[0]};Start-Sleep -Milliseconds 100}while([DateTime]::UtcNow -lt $until)
 throw ('Expected unique window '+$Title+'; observed '+(@(Get-SetupWindows | ForEach-Object {$_.title+':'+(Get-ChildrenText $_.handle)}) -join '; '))
}
function Click([IntPtr]$Window,[string]$Caption) {
 $script:FoundButton=[IntPtr]::Zero;$script:Caption=$Caption
 [void][SetupWindows]::EnumChildWindows($Window,{param($h,$l)if((Window-Text $h) -eq $script:Caption){$script:FoundButton=$h};return $true},[IntPtr]::Zero)
 Check ($script:FoundButton -ne [IntPtr]::Zero) ('Missing button '+$Caption)
 Check ([FixedMouse]::SetForegroundWindow($Window)) 'Cannot activate exact EXE'
 Start-Sleep -Milliseconds 150
 $r=New-Object SetupWindows+RECT;Check ([SetupWindows]::GetWindowRect($script:FoundButton,[ref]$r)) 'No button bounds'
 Check ([FixedMouse]::SetCursorPos([int](($r.left+$r.right)/2),[int](($r.top+$r.bottom)/2))) 'Cannot position pointer'
 [FixedMouse]::mouse_event(2,0,0,0,[UIntPtr]::Zero);[FixedMouse]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
}
function Status([IntPtr]$Window,[string]$Pattern){
 $until=[DateTime]::UtcNow.AddSeconds(25)
 do{Start-Sleep -Milliseconds 100;$text=Get-ChildrenText $Window}while($text -notmatch $Pattern -and [DateTime]::UtcNow -lt $until)
 Check ($text -match $Pattern) ('Missing '+$Pattern+'; observed '+$text)
}
function Launches {if(Test-Path (Join-Path $root 'steam-launches.txt')){@(Get-Content (Join-Path $root 'steam-launches.txt'))}}
function Assert-Launch([int]$Previous){
 $until=[DateTime]::UtcNow.AddSeconds(20)
 do{Start-Sleep -Milliseconds 100;$lines=@(Launches)}while($lines.Count -eq $Previous -and [DateTime]::UtcNow -lt $until)
 Check ($lines.Count -eq $Previous+1 -and $lines[-1] -ceq ('-applaunch 5335510 -moon-connect '+$expected)) 'Wrong actual inert Steam args'
}
function Stop-InertGame {
 Get-CimInstance Win32_Process -Filter "Name='MoonSweepers.exe'" | Where-Object {$_.ExecutablePath -eq (Join-Path $game 'MoonSweepers.exe')} | ForEach-Object {Stop-Process -Id $_.ProcessId -Force}
}
function Close-Setup([IntPtr]$Window){
 [void][SetupWindows]::PostMessage($Window,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
 Check ($script:p.WaitForExit(15000) -and $script:p.ExitCode -eq 0) 'Setup close failed';$script:p=$null
}
try {
 [IO.File]::WriteAllText((Join-Path $root 'fixture-marker'),'isolated')
 [IO.File]::WriteAllText((Join-Path $game 'GameAssembly.dll'),'INERT CI ASSEMBLY - NOT A LICENSED GAME')
 [IO.File]::WriteAllText((Join-Path $root 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
 $save=Join-Path $game 'newer-local-save.moon';$settings=Join-Path $game 'cloud-settings.txt'
 [IO.File]::WriteAllText($save,'SYNTHETIC NEWER SAVE');[IO.File]::WriteAllText($settings,'SYNTHETIC CLOUD SETTINGS')
 $before=@((Get-FileHash $save).Hash,(Get-FileHash $settings).Hash)
 Add-Type -Path (Join-Path $PSScriptRoot 'fixture_steam.cs') -OutputAssembly (Join-Path $root 'steam.exe') -OutputType ConsoleApplication
 Add-Type -TypeDefinition 'public class InertFixedGame {public static void Main(){System.Threading.Thread.Sleep(120000);}}' -OutputAssembly (Join-Path $game 'MoonSweepers.exe') -OutputType ConsoleApplication
 New-Item $key -Force | Out-Null;New-ItemProperty $key -Name SteamExe -Value (Join-Path $root 'steam.exe') -PropertyType String | Out-Null
 $modules=Join-Path $root 'modules';$module=Join-Path $modules 'CimCmdlets';New-Item -ItemType Directory $module -Force | Out-Null
 Copy-Item (Join-Path $PSScriptRoot 'fixture-boundary.psm1') (Join-Path $module 'FixtureBoundary.psm1')
 [IO.File]::WriteAllText((Join-Path $module 'CimCmdlets.psd1'),"@{RootModule='FixtureBoundary.psm1';ModuleVersion='1.0.0';FunctionsToExport=@('Get-CimInstance','Get-FileHash','Get-Process');CmdletsToExport=@();AliasesToExport=@()}")
 # The installed launcher parses its record and checks GameAssembly BEFORE CIM.
 # Advertise a TEST-ONLY Utility seam so that earlier check sees the inert hash too.
 $utility=Join-Path $modules 'Microsoft.PowerShell.Utility';New-Item -ItemType Directory $utility -Force | Out-Null
 Copy-Item (Join-Path $PSScriptRoot 'fixture-boundary.psm1') (Join-Path $utility 'FixtureBoundary.psm1')
 [IO.File]::WriteAllText((Join-Path $utility 'Microsoft.PowerShell.Utility.psd1'),"@{RootModule='FixtureBoundary.psm1';ModuleVersion='1.0.0';FunctionsToExport=@('ConvertFrom-Json','Get-CimInstance','Get-FileHash','Get-Process');CmdletsToExport=@();AliasesToExport=@()}")
 $env:MOON_FIXTURE_ROOT=$root;$env:PSModulePath=$modules+';'+$oldModulePath
 if(-not(Get-Process explorer -ErrorAction SilentlyContinue)){Start-Process "$env:SystemRoot\explorer.exe" | Out-Null;Start-Sleep -Seconds 2}
 $prior=@(Get-ChildItem $env:TEMP -Directory -Filter 'MoonSweepers-Client-*' | ForEach-Object {$_.FullName})
 $p=Get-Process -Id ([SetupLimitedToken]::Start($exe));$null=$p.Handle
 $window=(Wait-Window 'FIXED SERVER.*private candidate').handle
 Check ((Get-ChildrenText $window) -match $expected) 'Wrong embedded fixed ID'
 $foreign=Join-Path $game 'version.dll';[IO.File]::WriteAllText($foreign,'FOREIGN');$foreignHash=(Get-FileHash $foreign).Hash
 Click $window 'Install + shortcut';Status $window 'Foreign'
 Check ((Get-FileHash $foreign).Hash -eq $foreignHash) 'Foreign DLL mutated';Remove-Item $foreign
 Click $window 'Install + shortcut';Status $window 'Reversible candidate installed'
 Check (@(Launches).Count -eq 0) 'Install auto-started game'
 $recordPath=Join-Path $game 'moon-client-install.json';$record=Get-Content $recordPath -Raw -Encoding UTF8 | ConvertFrom-Json
 Check ($record.server_id -ceq $expected) 'Wrong persisted default';$shortcut=$record.shortcut_path
 Check ($shortcut -eq (Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'Join Moon Sweepers.lnk')) 'Wrong user desktop shortcut'
 $link=(New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
 Check ($link.Arguments -match '^-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "([^"]+)" -ShowErrors$') 'Unexpected .lnk command'
 Check ($Matches[1] -eq (Join-Path $game 'moon-client-launch.ps1')) 'Nonpersistent launcher'
 Check ($link.Arguments -notmatch '(?i)password|ticket|token') 'Credential-shaped shortcut'
 Click $window 'Join now...';$confirm=Wait-Window '^Confirm Join$';Click $confirm.handle '&No'
 Status $window 'Join cancelled';Check (@(Launches).Count -eq 0) 'Cancel launched game'
 Click $window 'Join now...';$confirm=Wait-Window '^Confirm Join$';Click $confirm.handle '&Yes'
 Assert-Launch 0;Status $window ('joining '+$expected);Stop-InertGame
 Close-Setup $window
 Check (@(Get-ChildItem $env:TEMP -Directory -Filter 'MoonSweepers-Client-*' | Where-Object {$_.FullName -notin $prior}).Count -eq 0) 'Extraction remains'
 Remove-Item $exe
 $invoke=Join-Path $root 'click-shortcut.ps1'
 [IO.File]::WriteAllText($invoke,('$launch=Start-Process -FilePath '''+$shortcut.Replace("'","''")+''' -PassThru; $launch.WaitForExit(); exit $launch.ExitCode'))
 $child=Get-Process -Id ([SetupLimitedToken]::Start("$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe",('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$invoke+'"')));$null=$child.Handle
 Assert-Launch 1;Check ($child.WaitForExit(15000) -and $child.ExitCode -eq 0) 'Actual desktop shortcut did not complete';Stop-InertGame
 $p=Get-Process -Id ([SetupLimitedToken]::Start($sourceExe));$null=$p.Handle
 $window=(Wait-Window 'FIXED SERVER.*private candidate').handle
 Click $window 'Recover';Status $window 'No pending transaction'
 Click $window 'Uninstall / undo';Status $window 'Restored the exact prior installation'
 Check (-not(Test-Path $shortcut) -and -not(Test-Path $recordPath) -and -not(Test-Path $foreign)) 'Uninstall did not restore absence'
 Close-Setup $window
 Check ((Get-FileHash $save).Hash -eq $before[0] -and (Get-FileHash $settings).Hash -eq $before[1]) 'Sentinel changed'
 $result=[ordered]@{commit=$env:GITHUB_SHA;exe_sha256=$exeHash.ToLower();embedded_id=$expected;actual_exe_gui_install=$true;explicit_join_and_cancel=$true;actual_desktop_lnk_after_exe_and_extraction_removed=$true;foreign_dll_refused=$true;recover_and_uninstall=$true;sentinels_unchanged=$true;mock_boundaries=@('inert GameAssembly hash','inert adapter-module observation');native_game_or_multiplayer_validated=$false}
 $result | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $evidence 'fixed-join-result.json') -Encoding UTF8
 Write-Output ('PASS EXACT FIXED EXE AND REAL DESKTOP LINK '+($result | ConvertTo-Json -Compress -Depth 4))
} catch {
 Write-Host ('ORIGINAL FIXTURE FAILURE: '+($_ | Out-String))
 foreach($w in @(Get-SetupWindows)){Write-Host ($w.title+': '+(Get-ChildrenText $w.handle))}
 Write-Host ('Recorded fixture launches: '+(@(Launches) -join '; '))
 throw
} finally {
 if($child -and -not $child.HasExited){& taskkill.exe /PID $child.Id /T /F | Out-Null}
 if($p -and -not $p.HasExited){& taskkill.exe /PID $p.Id /T /F | Out-Null}
 Stop-InertGame
 $env:PSModulePath=$oldModulePath;$env:MOON_FIXTURE_ROOT=$oldFixture
 if(Test-Path $key){Remove-Item $key -Recurse -Force}
 if($shortcut -and (Test-Path $shortcut)){Remove-Item $shortcut -Force}
 Remove-Item $root -Recurse -Force -ErrorAction Continue
}


