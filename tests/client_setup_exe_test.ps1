# Actual executable + exact extracted payload tests. No game or Steam account used.
param([switch]$LibraryOnly)
$ErrorActionPreference='Stop'
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class SetupWindows {
 public delegate bool EnumProc(IntPtr hwnd,IntPtr p);
 [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb,IntPtr p);
 [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h,EnumProc cb,IntPtr p);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h,out uint p);
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h,IntPtr dc,uint f);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h,out RECT r);
 // Committed fixed-lane fixture818bc93: cross-process edits require WM_GETTEXT.
 [DllImport("user32.dll",CharSet=CharSet.Unicode,SetLastError=true)] static extern IntPtr SendMessageTimeout(IntPtr h,uint m,UIntPtr w,StringBuilder s,uint flags,uint timeout,out UIntPtr result);
 public static string ControlText(IntPtr h){var s=new StringBuilder(4096);UIntPtr result;if(SendMessageTimeout(h,13,(UIntPtr)4096,s,3,2000,out result)==IntPtr.Zero)return "[live-control-read-failed]";return s.ToString();}
 [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y);
 [DllImport("user32.dll")] public static extern void mouse_event(uint flags,uint x,uint y,uint data,UIntPtr extra);
 public struct RECT { public int left,top,right,bottom; }
}
'@
function Check($c,$m) { if(-not $c){throw $m} }
function Invoke-SetupMouse([IntPtr]$Window,[IntPtr]$Button) {
 # Actual input helper adapted from fixed-lane committed fixture2254a0a.
 Check ([SetupWindows]::SetForegroundWindow($Window)) 'Could not activate exact EXE window'
 Start-Sleep -Milliseconds 150
 $r=New-Object SetupWindows+RECT
 Check ([SetupWindows]::GetWindowRect($Button,[ref]$r)) 'Button bounds unavailable'
 Check ([SetupWindows]::SetCursorPos([int](($r.left+$r.right)/2),[int](($r.top+$r.bottom)/2))) 'Cursor positioning failed'
 [SetupWindows]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
 [SetupWindows]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
}
function Window-Text([IntPtr]$h) { $s=New-Object Text.StringBuilder 4096;[void][SetupWindows]::GetWindowText($h,$s,4096);$s.ToString() }
function Get-SetupWindows([int]$ProcessId=0) {
    $script:FoundWindows=New-Object Collections.ArrayList
    $script:SearchPid=$ProcessId
    [void][SetupWindows]::EnumWindows({param($h,$p)
        [uint32]$owner=0;[void][SetupWindows]::GetWindowThreadProcessId($h,[ref]$owner)
        $text=Window-Text $h
        if (($script:SearchPid -eq 0 -or $owner -eq $script:SearchPid) -and $text -match 'Moon Sweepers|Confirm Join') {
            [void]$script:FoundWindows.Add([pscustomobject]@{handle=$h;title=$text;pid=$owner})
        };return $true
    },[IntPtr]::Zero)
    return @($script:FoundWindows)
}
function Get-ChildrenText([IntPtr]$h) {
    $script:ChildTexts=New-Object Collections.ArrayList
    [void][SetupWindows]::EnumChildWindows($h,{param($c,$p) $t=[SetupWindows]::ControlText($c);if($t){[void]$script:ChildTexts.Add($t)};return $true},[IntPtr]::Zero)
    return ($script:ChildTexts -join ' | ')
}
function Run-Setup([string]$File,[string]$Arguments,[bool]$ExpectFailure=$false) {
    if($Arguments){$p=Start-Process -FilePath $File -ArgumentList $Arguments -PassThru}
    else{$p=Start-Process -FilePath $File -PassThru}
    $messages=New-Object Collections.ArrayList
    try {
        $until=[DateTime]::UtcNow.AddSeconds(45)
        while(-not $p.HasExited -and [DateTime]::UtcNow -lt $until) {
            foreach($w in @(Get-SetupWindows $p.Id)) {
                [void]$messages.Add((Get-ChildrenText $w.handle))
                [void][SetupWindows]::PostMessage($w.handle,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
            }
            Start-Sleep -Milliseconds 150;$p.Refresh()
        }
        Check $p.HasExited ('Setup timed out: '+$Arguments)
        $p.WaitForExit()
        if ($ExpectFailure) {Check ($p.ExitCode -ne 0) 'Expected setup refusal'}
        else {Check ($p.ExitCode -eq 0) ('EXE failed: '+($messages -join '; '))}
        return ($messages -join '; ')
    } finally {if(-not $p.HasExited){& taskkill.exe /PID $p.Id /T /F | Out-Null}}
}
if($LibraryOnly){return}
$repo=Split-Path -Parent $PSScriptRoot
$evidence=Join-Path $repo '.private/windows-exe'
$exe=Join-Path $evidence 'MoonSweepers-Client-Setup.exe'
$manifest=Get-Content (Join-Path $evidence 'payload-manifest.json') -Raw | ConvertFrom-Json
Check ((Get-FileHash $exe -Algorithm SHA256).Hash -eq $manifest.exe_sha256) 'Built EXE manifest mismatch'
$signature=Get-AuthenticodeSignature $exe
Check ($signature.Status -eq 'NotSigned') 'Unexpected signing status; evidence must be updated'
$fixture=Join-Path $env:TEMP ('Moon setup '+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $fixture | Out-Null
$save=Join-Path $fixture 'SAVE-SENTINEL.moon';$settings=Join-Path $fixture 'cloud-settings-sentinel.txt'
[IO.File]::WriteAllText($save,'synthetic newer local save DO NOT CHANGE')
[IO.File]::WriteAllText($settings,'synthetic cloud settings DO NOT CHANGE')
$before=@((Get-FileHash $save).Hash,(Get-FileHash $settings).Hash)
try {
    $priorTemp=@(Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'MoonSweepers-Client-*' | ForEach-Object {$_.Name})
    $null=Run-Setup $exe '--verify-only'
    $afterTemp=@(Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'MoonSweepers-Client-*' | ForEach-Object {$_.Name})
    Check (-not @($afterTemp | Where-Object {$_ -notin $priorTemp}).Count) 'Verification left extracted payload behind'
    $extract=Join-Path $fixture ("Player's "+[char]0x00e9+' space')
    $null=Run-Setup $exe ('--extract-to "'+$extract+'"')
    # RUNNER_TEMP may contain an 8.3 parent; avoid relative-path substring arithmetic.
    Push-Location -LiteralPath $extract
    try {$names=@(Get-ChildItem -Recurse -File | ForEach-Object {(Resolve-Path -LiteralPath $_.FullName -Relative).Substring(2).Replace('\','/')})}
    finally {Pop-Location}
    Check ($names.Count -eq 8) 'Unexpected executable payload member count'
    Check (-not (Compare-Object $names @($manifest.payload.name))) ('Executable payload allowlist differs: '+((Compare-Object $names @($manifest.payload.name)) | ConvertTo-Json -Compress))
    foreach($item in $manifest.payload){Check ((Get-FileHash (Join-Path $extract $item.name)).Hash -eq $item.sha256) ('Extracted hash mismatch: '+$item.name)}
    $acl=Get-Acl $extract
    Check $acl.AreAccessRulesProtected 'Extraction DACL not protected'
    Check ($acl.Access.Count -eq 2) 'Extraction grants unexpected identities'
    $failure=Run-Setup $exe ('--extract-to "'+$extract+'"') $true
    Check ($failure -match 'NEW') 'Existing directory refusal not visible'
    Check ((Get-FileHash (Join-Path $extract 'native/out/version.dll')).Hash -eq $manifest.payload[4].sha256) 'Existing target changed'
    # Corrupt an actual embedded script byte, not an invented external archive.
    $bad=Join-Path $fixture 'corrupted.exe'
    $bytes=[IO.File]::ReadAllBytes($exe)
    $ascii=[Text.Encoding]::ASCII.GetString($bytes)
    $offset=$ascii.IndexOf('param([switch]$LibraryOnly)')
    Check ($offset -gt 0) 'Cannot locate actual payload tamper fixture'
    $bytes[$offset]=$bytes[$offset] -bxor 1;[IO.File]::WriteAllBytes($bad,$bytes)
    $failure=Run-Setup $bad '--verify-only' $true
    Check ($failure -match 'verification failed') 'Tampered payload failure not visible'
    # Observe the real executable's GUI, no fixture switches in the executable.
    $p=Start-Process -FilePath $exe -PassThru
    try {
        $until=[DateTime]::UtcNow.AddSeconds(35);$windows=@()
        while($windows.Count -eq 0 -and [DateTime]::UtcNow -lt $until) {
            Start-Sleep -Milliseconds 250
            $windows=@(Get-SetupWindows | Where-Object {$_.title -match 'experimental preview'})
        }
        Check ($windows.Count -eq 1) 'Real EXE did not display expected candidate GUI'
        $w=$windows[0]
        $text=Get-ChildrenText $w.handle
        Check ($text -match 'Install \+ shortcut' -and $text -match 'No game starts') 'Actual GUI controls missing'
        $rect=New-Object SetupWindows+RECT
        [void][SetupWindows]::GetWindowRect($w.handle,[ref]$rect)
        $bitmap=New-Object Drawing.Bitmap(($rect.right-$rect.left),($rect.bottom-$rect.top))
        $graphics=[Drawing.Graphics]::FromImage($bitmap);$dc=$graphics.GetHdc()
        try {$captured=[SetupWindows]::PrintWindow($w.handle,$dc,2)} finally {$graphics.ReleaseHdc($dc);$graphics.Dispose()}
        Check $captured 'PrintWindow failed; screenshot not fabricated'
        $bitmap.Save((Join-Path $evidence 'actual-setup-ui.png'),[Drawing.Imaging.ImageFormat]::Png);$bitmap.Dispose()
        $failure=Run-Setup $exe '' $true
        Check ($failure -match 'already open') 'Concurrent executable did not visibly refuse'
        [void][SetupWindows]::PostMessage($w.handle,0x10,[IntPtr]::Zero,[IntPtr]::Zero)
        Check ($p.WaitForExit(15000)) 'GUI did not close cleanly'
        Check ($p.ExitCode -eq 0) 'GUI child exit failed'
    } finally {if(-not $p.HasExited){& taskkill.exe /PID $p.Id /T /F | Out-Null}}
    & (Join-Path $PSScriptRoot 'client_setup_exe_guards.ps1') -Exe $exe -Fixture $fixture
    # Run baseline engine suites AGAIN against exact extracted payload, not source-only.
    $testdir=Join-Path $extract 'tests';New-Item -ItemType Directory $testdir | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'client_*test.ps1') $testdir
    foreach($name in @('client_steam_discovery_test.ps1','client_transaction_test.ps1','client_installer_test.ps1','client_launcher_test.ps1','client_interruption_test.ps1','client_identity_test.ps1','client_setup_flow_test.ps1')) {
        $args=@('-NoLogo','-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',(Join-Path $testdir $name))
        if($name -eq 'client_interruption_test.ps1'){$args+='-FullMatrix'}
        & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" @args
        Check ($LASTEXITCODE -eq 0) ('Extracted engine suite failed: '+$name)
    }
    Check ((Get-FileHash $save).Hash -eq $before[0] -and (Get-FileHash $settings).Hash -eq $before[1]) 'Synthetic save/settings sentinel changed'
    $result=[ordered]@{commit=$env:GITHUB_SHA;exe_sha256=(Get-FileHash $exe).Hash.ToLower();exe_bytes=(Get-Item $exe).Length;adapter_sha256=$manifest.payload[4].sha256;authenticode=[string]$signature.Status;payload_count=$names.Count;actual_exe_executed=$true;gui_observed=$true;exe_normal_token_and_guard_tests=$true;extracted_payload_suites=7;sentinels_unchanged=$true;multiplayer_validated=$false}
    $result | ConvertTo-Json | Set-Content (Join-Path $evidence 'windows-result.json') -Encoding UTF8
    $result | ConvertTo-Json
} finally {Remove-Item $fixture -Recurse -Force}
