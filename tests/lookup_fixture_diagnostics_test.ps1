# Diagnostic serialization only; no hosts/cert changes, TLS server or game.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'lookup_fixture_helpers.ps1')
function Check($c,$m){if(-not $c){throw $m}}
$root=Join-Path (Split-Path $PSScriptRoot) ('.private/lookup-diagnostic-test-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $root -Force|Out-Null
$report=$null;$process=$null
try {
 [IO.File]::WriteAllText((Join-Path $root 'stderr.txt'),('x'*12000)+"`nINERT FIXTURE STARTUP FAILURE")
 [IO.File]::WriteAllText((Join-Path $root 'stdout.txt'),'INERT FIXTURE STDOUT')
 [IO.File]::WriteAllText((Join-Path $root 'key.pem'),'DO-NOT-EXPORT-PRIVATE-KEY-SENTINEL')
 $engine=(Get-Process -Id $PID).Path
 $process=Start-Process $engine -ArgumentList '-NoLogo -NoProfile -NonInteractive -Command exit 23' -PassThru
 $null=$process.Handle;$process.WaitForExit()
 $state=[pscustomobject]@{root=$root;python='fixture-python.exe';process=$process;port443Before=(Get-LookupPort443);hostsBytes='DO-NOT-EXPORT-HOSTS-SENTINEL';cert='DO-NOT-EXPORT-CERT-SENTINEL'}
 $report=Write-LookupListenerFailure $state 'start'
 Check (Test-Path $report) 'Diagnostic artifact absent'
 $raw=[IO.File]::ReadAllText($report);$saved=$raw|ConvertFrom-Json
 Check ($saved.python -ceq 'fixture-python.exe') 'Python executable missing'
 Check ($saved.process.exited -and $saved.process.exit_code -eq 23) 'Child exit status missing'
 Check ($saved.stderr_tail.Length -le 8192 -and $saved.stderr_tail.EndsWith('INERT FIXTURE STARTUP FAILURE')) 'stderr must retain a bounded tail'
 Check ($saved.stdout_tail -ceq 'INERT FIXTURE STDOUT') 'stdout missing'
 Check ($null -ne $saved.port443_before -and $null -ne $saved.port443_after) 'Listener snapshots missing'
 Check ($raw -notmatch 'DO-NOT-EXPORT|hostsBytes|key.pem') 'Diagnostic artifact exposed forbidden fixture files/state'
 [IO.File]::WriteAllText((Join-Path $root 'restart-stderr.txt'),'INERT RESTART FAILURE')
 [IO.File]::WriteAllText((Join-Path $root 'restart-stdout.txt'),'INERT RESTART STDOUT')
 Remove-Item $report;$report=Write-LookupListenerFailure $state 'restart'
 $saved=[IO.File]::ReadAllText($report)|ConvertFrom-Json
 Check ($saved.stderr_tail -ceq 'INERT RESTART FAILURE' -and $saved.stdout_tail -ceq 'INERT RESTART STDOUT') 'Restart diagnostics read wrong streams'
 Write-Output 'PASS bounded listener diagnostics: process exit, Python path, port snapshots, start/restart streams; no keys/hosts/certs'
} finally {
 if($report -and (Test-Path $report)){Remove-Item $report}
 if($process){$process.Dispose()}
 Remove-Item $root -Recurse -Force
}
