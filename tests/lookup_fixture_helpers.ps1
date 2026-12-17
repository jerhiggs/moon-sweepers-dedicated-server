# Disposable hosted Windows runner only. Trust and hosts edits are restored.
function Read-LookupDiagnosticTail([string]$Path) {
 if(-not [IO.File]::Exists($Path)){return '[not created]'}
 $stream=$null
 try {
  $stream=[IO.File]::Open($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::ReadWrite)
  [void]$stream.Seek([Math]::Max(0,$stream.Length-8192),[IO.SeekOrigin]::Begin)
  $buffer=New-Object byte[] 8192;$count=$stream.Read($buffer,0,$buffer.Length)
  return [Text.Encoding]::UTF8.GetString($buffer,0,$count)
 }catch{return ('[read failed: '+$_.Exception.GetType().Name+']')}
 finally{if($stream){$stream.Dispose()}}
}
function Get-LookupPort443 {
 try {
  $ports=@([Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners()|Where-Object {$_.Port -eq 443}|ForEach-Object {$_.ToString()}|Select-Object -First 8)
  return [pscustomobject]@{query_ok=$true;listening=($ports.Count -gt 0);endpoints=$ports}
 }catch{return [pscustomobject]@{query_ok=$false;listening=$null;error=$_.Exception.GetType().Name}}
}
function Write-LookupListenerFailure($State,[ValidateSet('start','restart')][string]$Phase) {
 $status=[ordered]@{pid=$null;exited=$null;exit_code=$null}
 if($State.process){
  try{$State.process.Refresh();$status.pid=$State.process.Id;$status.exited=$State.process.HasExited;if($status.exited){$status.exit_code=$State.process.ExitCode}}
  catch{$status.query_error=$_.Exception.GetType().Name}
 }
 $prefix='';if($Phase -eq 'restart'){$prefix='restart-'}
 # Explicit fields only: never serialize State (hosts backup/certificate) or copy TLS files.
 $record=[ordered]@{phase=$Phase;python=$State.python;process=$status;port443_before=$State.port443Before;port443_after=(Get-LookupPort443);stderr_tail=(Read-LookupDiagnosticTail (Join-Path $State.root ($prefix+'stderr.txt')));stdout_tail=(Read-LookupDiagnosticTail (Join-Path $State.root ($prefix+'stdout.txt')))}
 $json=$record|ConvertTo-Json -Depth 6
 Write-Host ('TLS fixture failure diagnostics: '+$json)
 try {
  $folder=Join-Path (Split-Path $PSScriptRoot) '.private/windows-exe/lookup-fixture-diagnostics'
  New-Item -ItemType Directory $folder -Force|Out-Null
  $file=Join-Path $folder ($Phase+'-'+[Guid]::NewGuid().ToString('N')+'.json')
  [IO.File]::WriteAllText($file,$json,[Text.UTF8Encoding]::new($false))
  return $file
 }catch{Write-Warning ('Could not retain TLS fixture diagnostics: '+$_.Exception.GetType().Name)}
}
function Start-LookupFixture([string]$Root) {
 if($env:GITHUB_ACTIONS -ne 'true'){throw 'TLS fixtures require disposable GitHub runner'}
 $tls=Join-Path $Root 'tls';New-Item -ItemType Directory $tls -Force|Out-Null
 $hosts=Join-Path $env:SystemRoot 'System32/drivers/etc/hosts'
 $state=[pscustomobject]@{root=$tls;hosts=$hosts;hostsBytes=[IO.File]::ReadAllBytes($hosts);cert=$null;process=$null;python=$null;port443Before=$null}
 try {
  $openssl='C:\Program Files\Git\usr\bin\openssl.exe'
  $certProcess=Start-Process $openssl -ArgumentList ('req -x509 -newkey rsa:2048 -nodes -keyout "'+(Join-Path $tls 'key.pem')+'" -out "'+(Join-Path $tls 'cert.pem')+'" -days 1 -subj /CN=moonsweepers.nocreepers.net -addext subjectAltName=DNS:moonsweepers.nocreepers.net') -PassThru -Wait -WindowStyle Hidden -RedirectStandardError (Join-Path $tls 'cert-stderr.txt')
  if($certProcess.ExitCode -ne 0){throw 'Fixture certificate generation failed'}
  $state.cert=Import-Certificate -FilePath (Join-Path $tls 'cert.pem') -CertStoreLocation Cert:\LocalMachine\Root
  [IO.File]::AppendAllText($hosts,"`r`n127.0.0.1 moonsweepers.nocreepers.net`r`n")
  & ipconfig.exe /flushdns | Out-Null
  [IO.File]::WriteAllText((Join-Path $tls 'mode.txt'),'A')
  $python=(Get-Command python.exe).Source;$state.python=$python;$state.port443Before=Get-LookupPort443
  $state.process=Start-Process $python -ArgumentList ('"'+(Join-Path $PSScriptRoot 'lookup_fixture.py')+'" --root "'+$tls+'"') -PassThru -WindowStyle Hidden -RedirectStandardError (Join-Path $tls 'stderr.txt') -RedirectStandardOutput (Join-Path $tls 'stdout.txt')
  try{$null=$state.process.Handle}catch{} # Retain exit status even if startup fails quickly.
  $until=[DateTime]::UtcNow.AddSeconds(15)
  while(-not(Test-Path (Join-Path $tls 'ready.txt')) -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 100}
  if(-not(Test-Path (Join-Path $tls 'ready.txt'))){throw 'TLS fixture listener failed'}
  return $state
 }catch{$null=Write-LookupListenerFailure $state 'start';Stop-LookupFixture $state;throw}
}
function Set-LookupMode($State,[string]$Mode) {
 $target=Join-Path $State.root 'mode.txt';$temp=Join-Path $State.root 'mode.new'
 [IO.File]::WriteAllText($temp,$Mode);Move-Item $temp $target -Force
}
function Restart-LookupListener($State) {
 try {
 $python=(Get-Command python.exe).Source;$State.python=$python;$State.port443Before=Get-LookupPort443
 Remove-Item (Join-Path $State.root 'ready.txt') -ErrorAction SilentlyContinue
 $State.process=Start-Process $python -ArgumentList ('"'+(Join-Path $PSScriptRoot 'lookup_fixture.py')+'" --root "'+$State.root+'"') -PassThru -WindowStyle Hidden -RedirectStandardError (Join-Path $State.root 'restart-stderr.txt') -RedirectStandardOutput (Join-Path $State.root 'restart-stdout.txt')
 try{$null=$State.process.Handle}catch{}
 $until=[DateTime]::UtcNow.AddSeconds(15)
 while(-not(Test-Path (Join-Path $State.root 'ready.txt')) -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 100}
 if(-not(Test-Path (Join-Path $State.root 'ready.txt'))){throw 'Fixture listener restart failed'}
 }catch{$null=Write-LookupListenerFailure $State 'restart';throw}
}
function Stop-LookupFixture($State) {
 if(-not $State){return}
 if($State.process -and -not $State.process.HasExited){Stop-Process -Id $State.process.Id -Force}
 if($State.cert){Remove-Item ('Cert:\LocalMachine\Root\'+$State.cert.Thumbprint) -Force}
 [IO.File]::WriteAllBytes($State.hosts,$State.hostsBytes)
 & ipconfig.exe /flushdns | Out-Null
}
