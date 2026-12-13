# Real TLS/status/read-deadline fixtures against the unchanged fixed-origin transport.
param([string]$Helper=(Join-Path $PSScriptRoot '../scripts/client-transaction.ps1'))
$ErrorActionPreference='Stop'
. $Helper
. (Join-Path $PSScriptRoot 'lookup_fixture_helpers.ps1')
function Check($c,$m){if(-not $c){throw $m}}
$root=Join-Path $env:TEMP ('moon-transport-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $root|Out-Null
$state=$null;$count=0
try {
 # Actual approved public endpoint, trusted system TLS and production transport.
 $live=Get-MoonLookupResponse
 $id=ConvertFrom-MoonLookup $live
 Write-Output ('LIVE CLIENT LOOKUP '+$live)
 Check ($id -match '^[0-9]{17}$') 'Live integration did not return an ID'
 $state=Start-LookupFixture $root
 foreach($pair in @(@('A','90071992547422265'),@('B','90071992547464241'))) {
  Set-LookupMode $state $pair[0]
  try{Check ((Resolve-MoonServer) -eq $pair[1]) ('TLS rotation '+$pair[0])}catch{
   Write-Output ('FIXTURE DNS '+([Net.Dns]::GetHostAddresses('moonsweepers.nocreepers.net') -join ','))
   if(Test-Path (Join-Path $state.root 'requests.jsonl')){Write-Output (Get-Content (Join-Path $state.root 'requests.jsonl') -Raw)}
   Write-Output (Get-Content (Join-Path $state.root 'stderr.txt') -Raw)
   Write-Output ('NET SECURITY PROTOCOL '+[Net.ServicePointManager]::SecurityProtocol)
   $diagnosticHandler=[Net.Http.HttpClientHandler]::new();$diagnosticHandler.UseProxy=$false
   $diagnosticClient=[Net.Http.HttpClient]::new($diagnosticHandler);$diagnosticClient.Timeout=[TimeSpan]::FromSeconds(9)
   $diagnosticClient.DefaultRequestHeaders.UserAgent.ParseAdd('MoonSweepersJoin/1.0')
   try{$r=$diagnosticClient.GetAsync('https://moonsweepers.nocreepers.net/v1/server').GetAwaiter().GetResult();Write-Output ('NET DIAGNOSTIC '+$r.StatusCode+' '+$r.Content.ReadAsStringAsync().GetAwaiter().GetResult())}catch{Write-Output ('NET DIAGNOSTIC ERROR '+$_.Exception.ToString())}finally{$diagnosticClient.Dispose()}
   $probe=Join-Path $state.root 'fresh-process.ps1'
   [IO.File]::WriteAllText($probe,('. '''+$Helper.Replace("'","''")+'''; Get-MoonLookupResponse'))
   & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $probe
   Write-Output ('FRESH TRANSPORT PROCESS EXIT '+$LASTEXITCODE)
   throw
  }
  $count++
 }
 foreach($mode in @('503','redirect','stale','future','wrong-app','wrong-build','wrong-id','not-ready','malformed','oversized','oversized-stream','html','timeout','slow-body')) {
  Set-LookupMode $state $mode
  $timer=[Diagnostics.Stopwatch]::StartNew();$failure=$null;$ids=@()
  try{$ids=@(Resolve-MoonServer)}catch{$failure=$_}
  $timer.Stop()
  Check ($failure -and $ids.Count -eq 0) ('Accepted '+$mode)
  Check ($failure.Exception.Message -match 'unavailable.*No saved server ID was used') ('Unfriendly '+$mode)
  Check ($timer.Elapsed.TotalSeconds -lt 12) ('Unbounded '+$mode)
  $count++
 }
 # A fresh HttpClient per lookup cannot silently reuse a previously trusted connection.
 Remove-Item ('Cert:\LocalMachine\Root\'+$state.cert.Thumbprint) -Force;$state.cert=$null
 Set-LookupMode $state 'A'
 $failure=$null;try{$null=Resolve-MoonServer}catch{$failure=$_}
 Check ($null -ne $failure) 'Untrusted TLS certificate was accepted';$count++
 Stop-Process -Id $state.process.Id -Force;$state.process=$null
 $failure=$null;try{$null=Resolve-MoonServer}catch{$failure=$_}
 Check ($null -ne $failure) 'Offline connection used cached ID';$count++
 $requests=@(Get-Content (Join-Path $state.root 'requests.jsonl')|ForEach-Object{$_|ConvertFrom-Json})
 Check (@($requests|Where-Object {$_.path -ne '/v1/server' -or $_.credentials -or $_.ua -ne 'MoonSweepersJoin/1.0'}).Count -eq 0) 'Transport request identity/credential policy differs'
 Write-Output ('PASS real HTTPS transport: '+$count+' cases; production live lookup, A/B rotation, negative status/parser/TLS/offline/shared timeout, no credential requests')
}finally{Stop-LookupFixture $state;Remove-Item $root -Recurse -Force}
