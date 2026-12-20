param([string]$Child='', [string]$Root='', [string]$Point='', [switch]$FullMatrix)
# Inert filesystem fixtures. Child exit 77 skips catch/finally, unlike throwing.
# Steam/CIM/hash inputs are fixtures; Windows uses real WScript.Shell shortcuts.
# Load before defining fixtures: Windows PowerShell lazy module import can
# otherwise replace a same-named fixture function midway through the installer.
Import-Module Microsoft.PowerShell.Utility,Microsoft.PowerShell.Management
$ErrorActionPreference='Stop'
function Check($c,$m) { if (-not $c) { throw $m } }
function Hash-OrAbsent($p) { if (Test-Path -LiteralPath $p) { return (Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }; return 'ABSENT' }
if ($Child) {
    $game=Join-Path $Root 'steamapps/common/MoonSweepers'
    $global:InterruptionRecordWrites=0
    function Get-ItemProperty { return [pscustomobject]@{SteamExe=(Join-Path $Root 'steam.exe')} }
    function Get-CimInstance {}
    function Get-FileHash {
        param($LiteralPath,$Algorithm)
        if ([IO.Path]::GetFileName($LiteralPath) -eq 'GameAssembly.dll') { return [pscustomobject]@{Hash='f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00'} }
        Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath -Algorithm SHA256
    }
    function Hit($name) { if ($Point -eq $name) { [Environment]::Exit(77) } }
    function Copy-Item {
        param($LiteralPath,$Destination,[switch]$Force)
        $stage=@{'version.dll'='dll';'moon-client-transaction.ps1'='helper';'moon-client-launch.ps1'='launcher'}[[IO.Path]::GetFileName($Destination)]
        if ($Child -in @('Recover','Uninstall')) { $stage='restore-'+$stage }
        if ($stage) { Hit ($stage+'-before');if ($Point -eq ($stage+'-partial')) { [IO.File]::WriteAllText($Destination,'INTERRUPTED PARTIAL WRITE');[Environment]::Exit(77) } }
        Microsoft.PowerShell.Management\Copy-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force
        if ($stage) { Hit ($stage+'-after') }
    }
    function Move-Item {
        param($LiteralPath,$Destination,[switch]$Force)
        $stage=''
        if ([IO.Path]::GetFileName($Destination) -eq 'moon-client-install.json') { $global:InterruptionRecordWrites++;$stage='record'+$global:InterruptionRecordWrites }
        if ([IO.Path]::GetFileName($Destination) -eq '.moon-client-recovery.json') { $stage='journal' }
        if ($stage) { Hit ($stage+'-before');if ($Point -eq ($stage+'-partial')) { [IO.File]::WriteAllText($Destination,'INTERRUPTED PARTIAL WRITE');[Environment]::Exit(77) } }
        Microsoft.PowerShell.Management\Move-Item -LiteralPath $LiteralPath -Destination $Destination -Force:$Force
        if ($stage) { Hit ($stage+'-after') }
    }
    function Remove-Item {
        param($LiteralPath,[switch]$Force,[switch]$Recurse)
        $stage=if ($Child -in @('Install','InstallProfile') -and [IO.Path]::GetFileName($LiteralPath) -eq '.moon-client-recovery.json') { 'commit' } elseif ($Child -eq 'InstallProfile' -and [IO.Path]::GetFileName($LiteralPath) -eq 'join.lnk') { 'migration-old' } elseif ([IO.Path]::GetFileName($LiteralPath) -eq 'version.dll') { 'restore-dll' } else { '' }
        if ($stage) { Hit ($stage+'-before') }
        Microsoft.PowerShell.Management\Remove-Item -LiteralPath $LiteralPath -Force:$Force -Recurse:$Recurse
        if ($stage) { Hit ($stage+'-after') }
    }
    function New-Object {
        param($ComObject)
        if ($env:OS -eq 'Windows_NT') { $real=Microsoft.PowerShell.Utility\New-Object -ComObject $ComObject } else { $real=$null }
        $shell=[pscustomobject]@{Real=$real}
        $shell | Add-Member ScriptMethod CreateShortcut {
            param($path)
            $realLink=if ($this.Real) { $this.Real.CreateShortcut($path) } else { $null }
            $link=[pscustomobject]@{Path=$path;Real=$realLink;TargetPath='';Arguments='';WorkingDirectory='';IconLocation='';Description=''}
            if ($realLink) { $link.TargetPath=$realLink.TargetPath;$link.Arguments=$realLink.Arguments }
            $link | Add-Member ScriptMethod Save {
                Hit 'shortcut-before'
                if ($Point -eq 'shortcut-partial') { [IO.File]::WriteAllText($this.Path,'PARTIAL SHORTCUT');[Environment]::Exit(77) }
                if ($this.Real) {
                    foreach ($p in @('TargetPath','Arguments','WorkingDirectory','IconLocation','Description')) { $this.Real.$p=$this.$p }
                    $this.Real.Save()
                } else { [IO.File]::WriteAllText($this.Path,($this.Arguments+' INERT SHORTCUT FIXTURE')) }
                Hit 'shortcut-after'
            }
            return $link
        }
        return $shell
    }
    function Start-Process { throw 'UNEXPECTED STEAM LAUNCH' }
    $installer=Join-Path $Root 'package/scripts/install-client.ps1'
    $args=@{GamePath=$game;Action=$Child}
    if ($Child -in @('Install','Shortcut')) { $args.ServerId='90299459733472267';$args.ShortcutPath=Join-Path $Root 'join.lnk' }
    if ($Child -eq 'InstallProfile') { $args.Action='Install';$args.Profile='jeremy';$args.ShortcutPath=Join-Path $Root ('Join Jeremy'+[char]0x2019+'s Moon Sweepers.lnk') }
    if (-not $env:SystemRoot) { $env:SystemRoot=$Root }
    if ($Child -eq 'InstallNoShortcut') { $args.Action='Install';$args.NoDesktopShortcut=$true }
    if ($Child -eq 'InstallBadShortcut') { $args.Action='Install';$args.ServerId='90299459733472267';$args.ShortcutPath=Join-Path $Root 'join.txt' }
    & $installer @args
    exit 0
}
$rootBase=Join-Path ([IO.Path]::GetTempPath()) ('moon-interruption-'+[Guid]::NewGuid().ToString('N'))
$engine=(Get-Process -Id $PID).Path
function Run-Child($action,$point='') {
    $childArgs=@('-NoProfile','-NonInteractive','-File',$PSCommandPath,'-Child',$action,'-Root',$script:caseRoot)
    if ($point) { $childArgs+=@('-Point',$point) }
    # WinPS 5.1 turns native stderr into ErrorRecords. Expected refusal exits
    # must be captured and asserted, not terminate the parent harness early.
    $previous=$ErrorActionPreference
    try {
        $ErrorActionPreference='Continue'
        $output=& $engine @childArgs 2>&1
        $code=$LASTEXITCODE
    } finally { $ErrorActionPreference=$previous }
    return @{code=$code;output=($output | Out-String)}
}
$points=@('dll-after')
if ($FullMatrix) { $points=@('journal','dll','record1','helper','launcher','record2','shortcut','record3') | ForEach-Object { $_+'-before';$_+'-after' } }
if ($FullMatrix) { $points+=@('dll-partial','helper-partial','launcher-partial','record1-partial','record2-partial','record3-partial','shortcut-partial','commit-before','commit-after') }
$cases=0
try {
    foreach ($kind in @('fresh','upgrade','migration')) {
        $casePoints=$points
        if($kind -eq 'migration'){$casePoints+=@('migration-old-before','migration-old-after')}
        foreach ($point in $casePoints) {
            $script:caseRoot=Join-Path $rootBase ($kind+'-'+$point)
            $game=Join-Path $script:caseRoot 'steamapps/common/MoonSweepers'
            $package=Join-Path $script:caseRoot 'package'
            New-Item -ItemType Directory $game,(Join-Path $package 'scripts'),(Join-Path $package 'native/out') -Force | Out-Null
            foreach ($p in @('install-client.ps1','launch-client.ps1','client-transaction.ps1')) { Microsoft.PowerShell.Management\Copy-Item -LiteralPath (Join-Path $PSScriptRoot ('../scripts/'+$p)) -Destination (Join-Path $package ('scripts/'+$p)) }
            [IO.File]::WriteAllText((Join-Path $script:caseRoot 'steam.exe'),'INERT STEAM')
            [IO.File]::WriteAllText((Join-Path $script:caseRoot 'steamapps/appmanifest_5335510.acf'),'"appid" "5335510" "installdir" "MoonSweepers"')
            foreach ($p in @('MoonSweepers.exe','GameAssembly.dll')) { [IO.File]::WriteAllText((Join-Path $game $p),'INERT GAME') }
            $artifact=Join-Path $package 'native/out/version.dll'
            [IO.File]::WriteAllText($artifact,'INERT ADAPTER ONE')
            if ($kind -in @('upgrade','migration')) { $r=Run-Child 'Install';Check ($r.code -eq 0) ('Setup: '+$r.output) }
            $targets=@('version.dll','moon-client-install.json','moon-client-transaction.ps1','moon-client-launch.ps1') | ForEach-Object { Join-Path $game $_ }
            $targets+=Join-Path $script:caseRoot 'join.lnk'
            if($kind -eq 'migration'){$targets+=Join-Path $script:caseRoot ('Join Jeremy'+[char]0x2019+'s Moon Sweepers.lnk')}
            $before=@{};foreach ($p in $targets) { $before[$p]=Hash-OrAbsent $p }
            [IO.File]::WriteAllText($artifact,'INERT ADAPTER TWO')
            if ($kind -eq 'upgrade') { foreach ($p in @('client-transaction.ps1','launch-client.ps1')) { [IO.File]::AppendAllText((Join-Path $package ('scripts/'+$p)),"`n# INERT UPGRADE SCRIPT REVISION`n") } }
            $installAction='Install';if($kind -eq 'migration'){$installAction='InstallProfile'}
            $r=Run-Child $installAction $point
            Check ($r.code -eq 77) ('Crash seam not reached '+$kind+'/'+$point+': '+$r.output)
            $journal=Join-Path $game '.moon-client-recovery.json'
            if ($point -eq 'commit-after') {
                Check (-not (Test-Path $journal)) 'Committed install left journal'
                $r=Run-Child 'Uninstall';Check ($r.code -eq 0) ('Committed uninstall failed: '+$r.output)
            } elseif ($point -ne 'journal-before') {
                Check (Test-Path $journal) ('Missing pre-mutation recovery identity: '+$kind+'/'+$point)
                foreach ($action in @('Install','Shortcut','Launch')) {
                    $r=Run-Child $action
                    Check ($r.code -ne 0 -and $r.output -match 'Pending') ('Incomplete install not fenced: '+$action+': '+$r.output)
                }
                if ($point -eq 'dll-after') {
                    # Invalid identity, changed manifest or corrupted backup must never
                    # mutate any target; the original pending journal must survive.
                    $pending=Get-Content $journal -Raw | ConvertFrom-Json
                    $current=@{};foreach ($p in $targets) { $current[$p]=Hash-OrAbsent $p }
                    $corruptFiles=@($journal,(Join-Path $pending.directory 'manifest.json'))
                    if ($kind -eq 'upgrade') { $corruptFiles+=Join-Path $pending.directory '0.bin' }
                    foreach ($corrupt in $corruptFiles) {
                        $bytes=[IO.File]::ReadAllBytes($corrupt)
                        [IO.File]::WriteAllText($corrupt,'INVALID RECOVERY DATA')
                        $r=Run-Child 'Recover';Check ($r.code -ne 0) ('Corruption accepted: '+$corrupt)
                        foreach ($p in $targets) { Check ((Hash-OrAbsent $p) -eq $current[$p]) ('Corrupt recovery mutated '+$p) }
                        [IO.File]::WriteAllBytes($corrupt,$bytes)
                    }
                    $r=Run-Child 'Recover' 'restore-dll-after'
                    Check ($r.code -eq 77) ('Interrupted recovery seam not reached: '+$r.output)
                    Check (Test-Path $journal) 'Interrupted recovery lost identity'
                }
                $r=Run-Child 'Uninstall';Check ($r.code -eq 0) ('Recovery failed: '+$r.output)
            }
            foreach ($p in $targets) { Check ((Hash-OrAbsent $p) -eq $before[$p]) ('Original bytes/absence not restored: '+$kind+'/'+$point+'/'+$p) }
            Check (-not (Test-Path $journal)) 'Recovery journal remained'
            foreach ($retry in 1..2) {
                $r=Run-Child 'Recover';Check ($r.code -eq 0) ('Idempotent recovery failed: '+$r.output)
                foreach ($p in $targets) { Check ((Hash-OrAbsent $p) -eq $before[$p]) ('Repeated recovery changed original: '+$p) }
            }
            $cases++
        }
    }
    # The last case restored a complete prior shortcut installation.
    $r=Run-Child 'InstallBadShortcut';Check ($r.code -ne 0) 'Invalid shortcut accepted'
    Check (-not (Test-Path $journal)) ('Invalid shortcut left unrecoverable journal: '+$r.output)
    foreach ($p in $targets) { Check ((Hash-OrAbsent $p) -eq $before[$p]) ('Invalid shortcut mutated '+$p) }
    $r=Run-Child 'InstallNoShortcut';Check ($r.code -eq 0) ('No-shortcut upgrade failed: '+$r.output)
    $r=Run-Child 'Uninstall';Check ($r.code -eq 0) ('No-shortcut upgrade lost rollback scope: '+$r.output)
    foreach ($p in $targets) { Check ((Hash-OrAbsent $p) -eq $before[$p]) ('No-shortcut upgrade lost original '+$p) }
    Write-Output ('PASS '+$cases+' abrupt-install cases; exact original bytes/absence and pending install/launch fences (fixtures only)')
} finally { if (Test-Path $rootBase) { Remove-Item -LiteralPath $rootBase -Recurse -Force } }