# Disposable hosted Windows runner only. Trust and hosts edits are restored.
function Start-LookupFixture([string]$Root) {
 if($env:GITHUB_ACTIONS -ne 'true'){throw 'TLS fixtures require disposable GitHub runner'}
 $tls=Join-Path $Root 'tls';New-Item -ItemType Directory $tls -Force|Out-Null
 $hosts=Join-Path $env:SystemRoot 'System32/drivers/etc/hosts'
 $state=[pscustomobject]@{root=$tls;hosts=$hosts;hostsBytes=[IO.File]::ReadAllBytes($hosts);cert=$null;process=$null}
 try {
  $openssl='C:\Program Files\Git\usr\bin\openssl.exe'
  $certProcess=Start-Process $openssl -ArgumentList ('req -x509 -newkey rsa:2048 -nodes -keyout "'+(Join-Path $tls 'key.pem')+'" -out "'+(Join-Path $tls 'cert.pem')+'" -days 1 -subj /CN=moonsweepers.nocreepers.net -addext subjectAltName=DNS:moonsweepers.nocreepers.net') -PassThru -Wait -WindowStyle Hidden -RedirectStandardError (Join-Path $tls 'cert-stderr.txt')
  if($certProcess.ExitCode -ne 0){throw 'Fixture certificate generation failed'}
  $state.cert=Import-Certificate -FilePath (Join-Path $tls 'cert.pem') -CertStoreLocation Cert:\LocalMachine\Root
  [IO.File]::AppendAllText($hosts,"`r`n127.0.0.1 moonsweepers.nocreepers.net`r`n")
  & ipconfig.exe /flushdns | Out-Null
  [IO.File]::WriteAllText((Join-Path $tls 'mode.txt'),'A')
  $python=(Get-Command python.exe).Source
  $state.process=Start-Process $python -ArgumentList ('"'+(Join-Path $PSScriptRoot 'lookup_fixture.py')+'" --root "'+$tls+'"') -PassThru -WindowStyle Hidden -RedirectStandardError (Join-Path $tls 'stderr.txt')
  $until=[DateTime]::UtcNow.AddSeconds(15)
  while(-not(Test-Path (Join-Path $tls 'ready.txt')) -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 100}
  if(-not(Test-Path (Join-Path $tls 'ready.txt'))){throw 'TLS fixture listener failed'}
  return $state
 }catch{Stop-LookupFixture $state;throw}
}
function Set-LookupMode($State,[string]$Mode) {
 $target=Join-Path $State.root 'mode.txt';$temp=Join-Path $State.root 'mode.new'
 [IO.File]::WriteAllText($temp,$Mode);Move-Item $temp $target -Force
}
function Restart-LookupListener($State) {
 $python=(Get-Command python.exe).Source
 Remove-Item (Join-Path $State.root 'ready.txt') -ErrorAction SilentlyContinue
 $State.process=Start-Process $python -ArgumentList ('"'+(Join-Path $PSScriptRoot 'lookup_fixture.py')+'" --root "'+$State.root+'"') -PassThru -WindowStyle Hidden -RedirectStandardError (Join-Path $State.root 'restart-stderr.txt')
 $until=[DateTime]::UtcNow.AddSeconds(15)
 while(-not(Test-Path (Join-Path $State.root 'ready.txt')) -and [DateTime]::UtcNow -lt $until){Start-Sleep -Milliseconds 100}
 if(-not(Test-Path (Join-Path $State.root 'ready.txt'))){throw 'Fixture listener restart failed'}
}
function Stop-LookupFixture($State) {
 if(-not $State){return}
 if($State.process -and -not $State.process.HasExited){Stop-Process -Id $State.process.Id -Force}
 if($State.cert){Remove-Item ('Cert:\LocalMachine\Root\'+$State.cert.Thumbprint) -Force}
 [IO.File]::WriteAllBytes($State.hosts,$State.hostsBytes)
 & ipconfig.exe /flushdns | Out-Null
}
