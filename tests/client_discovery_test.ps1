# Pure parser/transport-policy tests; no live endpoint or game is contacted.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/client-transaction.ps1')
$script:Checks=0
function Check($Condition,[string]$Message) {
    if (-not $Condition) { throw ('FAIL '+$Message) }
    $script:Checks++
}
function Reject-Lookup([string]$Name,[string]$Json,[DateTimeOffset]$Now) {
    $failure=$null
    $output=[Collections.Generic.List[object]]::new()
    try { ConvertFrom-MoonLookup -Json $Json -Now $Now | ForEach-Object { $output.Add($_) } } catch { $failure=$_ }
    Check ($null -ne $failure) ($Name+' was accepted')
    Check ($output.Count -eq 0) ($Name+' emitted a partial server ID')
    Check ($failure.Exception.Message -ceq $script:FriendlyFailure) ($Name+' did not fail with the sanitized message')
}
function New-LookupJson([string]$Server='90071992547422265',[string]$Observed='2026-12-12T12:00:00Z',[string]$Expires='2026-12-12T12:01:00Z') {
    return ('{"schema_version":1,"ready":true,"server_id":"'+$Server+'","app_id":"5335510","build_id":"27529147","observed_at":"'+$Observed+'","expires_at":"'+$Expires+'"}')
}
$script:FriendlyFailure='Jeremy''s Moon Sweepers is unavailable or its server details could not be verified. Please try again shortly. No saved server ID was used.'
$now=[DateTimeOffset]::Parse('2026-12-12T12:00:30Z',[Globalization.CultureInfo]::InvariantCulture)
$a=New-LookupJson
$b=New-LookupJson -Server '90071992547464241'
Check ((ConvertFrom-MoonLookup -Json $a -Now $now) -ceq '90071992547422265') 'valid server A'
Check ((ConvertFrom-MoonLookup -Json $b -Now $now) -ceq '90071992547464241') 'valid server B'
$result=@(ConvertFrom-MoonLookup -Json $a -Now $now)
Check ($result.Count -eq 1 -and $result[0] -is [string]) 'parser must emit exactly one string'
# Strict JSON: token types, duplicates, escaped keys and malformed documents.
$invalid=@{
    'empty'=''; 'null'='null'; 'HTML'='<html>secret remote failure</html>'
    'array'=('['+$a+']'); 'truncated'=$a.Substring(0,$a.Length-1)
    'trailing object'=($a+'{}'); 'trailing comma'=$a.Replace('}',',}')
    'leading BOM'=([string][char]0xfeff+$a)
    'non JSON whitespace'=([string][char]0xa0+$a)
    'comment'=($a+'/* remote comment */')
    'single quotes'=$a.Replace('"',"'")
    'unknown key'=$a.Replace('}',',"extra":1}')
    'duplicate key'=$a.Replace('}',',"ready":true}')
    'duplicate with missing key'=$a.Replace('"build_id":"27529147"','"app_id":"5335510"')
    'escaped duplicate key'=$a.Replace('}',',"\u0072eady":true}')
    'escaped key'=$a.Replace('"ready"','"\u0072eady"')
    'case changed key'=$a.Replace('"ready"','"Ready"')
    'missing key'=$a.Replace(',"ready":true','')
    'object value'=$a.Replace('"build_id":"27529147"','"build_id":{}')
    'array value'=$a.Replace('"build_id":"27529147"','"build_id":[]')
    'oversized bytes'=($a+(' '*4096))
    'invalid UTF16'=($a+[string][char]0xd800)
}
foreach ($token in @('true','"1"','1.0','1e0','01','+1','2','null','false')) {
    $invalid['schema token '+$token]=$a.Replace('"schema_version":1','"schema_version":'+$token)
}
foreach ($token in @('1','"true"','false','null','TRUE','"1"')) {
    $invalid['ready token '+$token]=$a.Replace('"ready":true','"ready":'+$token)
}
foreach ($field in @('server_id','app_id','build_id','observed_at','expires_at')) {
    $pattern='"'+$field+'":"[^\"]*"'
    foreach ($token in @('1','true','null')) {
        $invalid[$field+' primitive '+$token]=[regex]::Replace($a,$pattern,('"'+$field+'":'+$token))
    }
}
$invalid['unquoted server']=$a.Replace('"90071992547422265"','90071992547422265')
$invalid['unquoted app']=$a.Replace('"5335510"','5335510')
$invalid['unquoted build']=$a.Replace('"27529147"','27529147')
$invalid['wrong app']=$a.Replace('5335510','5335511')
$invalid['wrong build']=$a.Replace('27529147','27085256')
foreach ($server in @('85568392920051769','18014398509494329','162129586585350201','90071992547409920','9007199254742226','090071992547422265','9007199254742226a','9007199254742226'+[string][char]0x0661,'90071992547422265 ','+90071992547422265','9.0071992547422265e16','9007199254742226\u0035','99999999999999999')) {
    $invalid['invalid server '+$server]=New-LookupJson -Server $server
}
foreach ($name in $invalid.Keys) { Reject-Lookup $name $invalid[$name] $now }
# JSON member order and legal JSON whitespace have no semantic significance.
$reordered=" `t`r`n"+'{"expires_at":"2026-12-12T12:01:00Z", "observed_at":"2026-12-12T12:00:00Z", "ready":true, "build_id":"27529147", "app_id":"5335510", "server_id":"90071992547422265", "schema_version":1}'+"`n"
Check ((ConvertFrom-MoonLookup $reordered $now) -ceq '90071992547422265') 'member order / JSON whitespace'
$exactLimit=$a+(' '*(4096-[Text.Encoding]::UTF8.GetByteCount($a)))
Check ((ConvertFrom-MoonLookup $exactLimit $now) -ceq '90071992547422265') 'exact 4096 byte document'
Reject-Lookup '4097 byte document' ($exactLimit+' ') $now
# Independent UTC/date/freshness checks (all comparisons use supplied Now).
foreach ($pair in @(
    @('2026-12-12T12:00:00+00:00','2026-12-12T12:01:00+00:00'),
    @('2026-12-12T12:00:00.1Z','2026-12-12T12:01:00.1234567Z'),
    @('2026-12-12T12:00:00.1234567+00:00','2026-12-12T12:01:00.1+00:00'),
    @('2026-12-12T12:00:35Z','2026-12-12T12:01:00Z'),
    @('2026-12-12T12:00:00Z','2026-12-12T12:02:00Z')
)) {
    Check ((ConvertFrom-MoonLookup (New-LookupJson -Observed $pair[0] -Expires $pair[1]) $now) -ceq '90071992547422265') ('valid UTC window '+$pair[0])
}
$badTimes=@{
    'stale'=@('2026-12-12T11:58:29Z','2026-12-12T12:00:29Z')
    'future over five seconds'=@('2026-12-12T12:00:35.0000001Z','2026-12-12T12:01:00Z')
    'expired'=@('2026-12-12T12:00:00Z','2026-12-12T12:00:29Z')
    'expires now'=@('2026-12-12T12:00:00Z','2026-12-12T12:00:30Z')
    'zero TTL'=@('2026-12-12T12:00:35Z','2026-12-12T12:00:35Z')
    'negative TTL'=@('2026-12-12T12:00:35Z','2026-12-12T12:00:34Z')
    'TTL over 120 seconds'=@('2026-12-12T12:00:00Z','2026-12-12T12:02:00.0000001Z')
}
foreach ($name in $badTimes.Keys) { Reject-Lookup $name (New-LookupJson -Observed $badTimes[$name][0] -Expires $badTimes[$name][1]) $now }
foreach ($stamp in @('2026-12-12T12:00:00','2026-12-12T12:00:00-00:00','2026-12-12T13:00:00+01:00','2026-12-12t12:00:00z','2026-12-12 12:00:00Z','2026-12-12T12:00:00.Z','2026-12-12T12:00:00.12345678Z','2026-02-30T12:00:00Z','2026-12-12T12:00:60Z','2026-12-12T24:00:00Z','12/12/2026 12:00:00','2026-12-12T12:00:00\u005a')) {
    Reject-Lookup ('bad observed '+$stamp) (New-LookupJson -Observed $stamp) $now
    Reject-Lookup ('bad expiry '+$stamp) (New-LookupJson -Expires $stamp) $now
}
$freshNow=[DateTimeOffset]::UtcNow
$fresh=New-LookupJson -Observed ($freshNow.AddSeconds(-1).ToString('o')) -Expires ($freshNow.AddSeconds(60).ToString('o'))
Check ((ConvertFrom-MoonLookup $fresh) -ceq '90071992547422265') 'default Now uses current UTC time'
Write-Output ('PASS discovery parser: '+$script:Checks+' assertions (no network)')
# Static transport policy is checked here; real TLS/status/stream fixtures run on
# Windows separately. Do not substitute a test URL or disable certificate checks.
$transport=Get-Command Get-MoonLookupResponse -CommandType Function -ErrorAction Stop
Check ($transport.Parameters.Count -eq 0) 'transport must not accept an endpoint override'
$source=$transport.ScriptBlock.ToString()
$requiredPolicies=@{
    'fixed HTTPS request'='HttpRequestMessage\]::new\(\[Net\.Http\.HttpMethod\]::Get,''https://moonsweepers\.nocreepers\.net/v1/server''\)'
    'no redirects'='\.AllowAutoRedirect\s*=\s*\$false'
    'no cookies'='\.UseCookies\s*=\s*\$false'
    'no default credentials'='\.UseDefaultCredentials\s*=\s*\$false'
    'no credentials'='\.Credentials\s*=\s*\$null'
    'no proxy'='\.UseProxy\s*=\s*\$false'
    'Accept JSON'='MediaTypeWithQualityHeaderValue\]::new\(''application/json''\)'
    'truthful app User-Agent'='\.UserAgent\.ParseAdd\(''MoonSweepersJoin/1\.0''\)'
    'no-cache'='\.NoCache\s*=\s*\$true'
    'no-store'='\.NoStore\s*=\s*\$true'
    'headers-first'='HttpCompletionOption\]::ResponseHeadersRead'
    'only 200'='\[int\]\$response\.StatusCode\s*-ne\s*200'
    'exact media type'='\.MediaType\s*-cne\s*''application/json'''
    'bounded declared length'='\.ContentLength\s*-gt\s*4096'
    'bounded read buffer'='\[byte\[\]\]::new\(4097\)'
    'reject extra byte'='\$used\s*-gt\s*4096'
    'strict UTF8 decoder'='UTF8Encoding\]::new\(\$false,\$true\)'
    'validate before returning'='ConvertFrom-MoonLookup\s+-Json\s+\$raw'
    'finite deadline with cleanup reserve'='\$deadlineMs\s*=\s*9000'
    'elapsed time deadline'='Stopwatch\]::StartNew\(\)'
    'remaining budget'='\$deadlineMs\s*-\s*\$timer\.ElapsedMilliseconds'
    'bounded Task.Wait'='\$Task\.Wait\(\[int\]\$remaining\)'
    'cancel deadline'='\.CancelAfter\(\$deadlineMs\)'
    'send token'='\.SendAsync\([^\r\n]*\$cancel\.Token\)'
    'read token'='\.ReadAsync\([^\r\n]*\$cancel\.Token\)'
    'wait for send'='&\s+\$wait\s+\$sendTask'
    'wait for stream acquisition'='&\s+\$wait\s+\$streamTask'
    'wait for read'='&\s+\$wait\s+\$readTask'
    'cancel pending operations'='\.Cancel\(\)'
    'dispose resources'='\.Dispose\(\)'
}
foreach ($name in $requiredPolicies.Keys) { Check ([regex]::IsMatch($source,$requiredPolicies[$name])) ('transport policy: '+$name) }
Check ($source -notmatch 'ServicePointManager|ServerCertificate|RemoteCertificate|Invoke-WebRequest|Invoke-RestMethod|Invoke-Expression|Start-Process') 'transport must not change global TLS, bypass certificates or execute remote data'
Check ($source -match 'finally\s*\{') 'transport cleans up on every path'
Check ($source.Contains($script:FriendlyFailure.Replace("'","''"))) 'transport uses friendly sanitized failure'
Write-Output ('PASS discovery transport source policy: '+$script:Checks+' cumulative assertions; network fixtures not run here')
# Exercise the production wait block with real completed/faulted/canceled and
# non-completing tasks, without opening a socket or altering production APIs.
$waitAssignment=$transport.ScriptBlock.Ast.Find({param($node)
    $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -ceq '$wait'
},$true)
Check ($null -ne $waitAssignment) 'deadline wait block exists'
$waitExpression=$waitAssignment.Right.Find({param($node) $node -is [Management.Automation.Language.ScriptBlockExpressionAst]},$true)
$wait=$waitExpression.ScriptBlock.GetScriptBlock()
$deadlineMs=1000
$timer=[Diagnostics.Stopwatch]::StartNew()
$done=[Threading.Tasks.TaskCompletionSource[int]]::new()
$done.SetResult(42)
$waitOutput=@(& $wait $done.Task)
Check ($waitOutput.Count -eq 0) 'completed transport task must emit no output'
$pending=[Threading.Tasks.TaskCompletionSource[int]]::new()
$deadlineMs=40
$timer.Restart()
$refused=$false
try { & $wait $pending.Task } catch { $refused=$true }
$timer.Stop()
Check $refused 'non-cancellable pending task times out'
Check ($timer.ElapsedMilliseconds -lt 1000) 'deadline wait is bounded even when task ignores cancellation'
Check (-not $pending.Task.IsCompleted) 'test task was genuinely pending'
$deadlineMs=0
$timer.Restart()
$refused=$false
try { & $wait $done.Task } catch { $refused=$true }
Check $refused 'an exhausted shared deadline rejects even a completed task'
foreach ($kind in @('fault','cancel')) {
    $task=[Threading.Tasks.TaskCompletionSource[int]]::new()
    if ($kind -eq 'fault') { $task.SetException([InvalidOperationException]::new('fixture task failure')) }
    else { $task.SetCanceled() }
    $deadlineMs=1000
    $timer.Restart()
    $refused=$false
    try { & $wait $task.Task } catch { $refused=$true }
    Check $refused ('transport wait rejects '+$kind)
}
$timer.Stop()
Write-Output ('PASS transport deadline unit tasks: '+$script:Checks+' cumulative assertions')
# The sole test override is the fixed transport, after all real-source checks.
# Each resolver invocation must consume a fresh response; no previous ID leaks
# through unavailable, malformed or stale responses.
$resolver=Get-Command Resolve-MoonServer -CommandType Function -ErrorAction Stop
Check ($resolver.Parameters.Count -eq 0) 'resolver must not accept endpoint or cache overrides'
$script:LookupCount=0
$script:LookupQueue=[Collections.Generic.Queue[object]]::new()
function Get-MoonLookupResponse {
    $script:LookupCount++
    $entry=$script:LookupQueue.Dequeue()
    if ($entry.failure) { throw $entry.failure }
    return $entry.json
}
try {
    $freshNow=[DateTimeOffset]::UtcNow
    $freshA=New-LookupJson -Observed ($freshNow.AddSeconds(-1).ToString('o')) -Expires ($freshNow.AddSeconds(60).ToString('o'))
    $freshB=$freshA.Replace('90071992547422265','90071992547464241')
    $script:LookupQueue.Enqueue(@{failure=$null;json=$freshA})
    $script:LookupQueue.Enqueue(@{failure=$null;json=$freshB})
    $resolvedA=@(Resolve-MoonServer)
    $resolvedB=@(Resolve-MoonServer)
    Check ($resolvedA.Count -eq 1 -and $resolvedA[0] -ceq '90071992547422265') 'fresh resolve A emits only ID A'
    Check ($resolvedB.Count -eq 1 -and $resolvedB[0] -ceq '90071992547464241') 'fresh resolve B replaces ID A'
    Check ($script:LookupCount -eq 2) 'each resolve performed a fresh lookup'
    $failures=@(
        @{failure='<html>503 private upstream diagnostic</html>';json=$null},
        @{failure='TLS fixture failure';json=$null},
        @{failure='timeout fixture failure';json=$null},
        @{failure=$null;json='<html>untrusted remote error</html>'},
        @{failure=$null;json=$freshB.Replace('"ready":true','"ready":false')},
        @{failure=$null;json=(New-LookupJson -Observed ($freshNow.AddSeconds(-121).ToString('o')) -Expires ($freshNow.AddSeconds(-1).ToString('o')))},
        @{failure=$null;json='{"schema_version":1,"ready":false}'},
        @{failure=$null;json=''}
    )
    foreach ($entry in $failures) {
        $script:LookupQueue.Enqueue($entry)
        $before=$script:LookupCount
        $failure=$null;$leaked=[Collections.Generic.List[object]]::new()
        try { Resolve-MoonServer | ForEach-Object { $leaked.Add($_) } } catch { $failure=$_ }
        Check ($null -ne $failure) 'failed lookup was rejected after a successful resolve'
        Check ($leaked.Count -eq 0) 'failed lookup emitted no cached/partial server ID'
        Check ($failure.Exception.Message -ceq $script:FriendlyFailure) 'resolver sanitized transport failure'
        Check ($script:LookupCount -eq ($before+1)) 'failed resolve still fetched exactly once'
    }
    $script:LookupQueue.Enqueue(@{failure=$null;json=$freshA})
    Check ((Resolve-MoonServer) -ceq '90071992547422265') 'fresh lookup recovers after errors without cached B'
    Check ($script:LookupQueue.Count -eq 0) 'all fixtures were consumed exactly once'
} finally {
    Set-Item -LiteralPath Function:Get-MoonLookupResponse -Value $transport.ScriptBlock
}
Write-Output ('PASS client discovery: '+$script:Checks+' assertions; parser, transport policy/deadlines, fresh resolver (no live network)')
