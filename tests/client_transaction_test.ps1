$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/client-transaction.ps1')
function Check($condition,$message) { if (-not $condition) { throw $message } }
$root=Join-Path ([IO.Path]::GetTempPath()) ('moon-transaction-test-'+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $root | Out-Null
try {
    $dll=Join-Path $root 'version.dll';$record=Join-Path $root 'moon-client-install.json';$launcher=Join-Path $root 'moon-client-launch.ps1'
    [IO.File]::WriteAllText($dll,'prior adapter');[IO.File]::WriteAllText($record,'prior record')
    $prior=Get-MoonHash $dll;$priorRecord=Get-MoonHash $record
    $tx=New-MoonTransaction $root @($dll,$record,$launcher)
    [IO.File]::WriteAllText($dll,'new adapter');[IO.File]::WriteAllText($record,'partial new record');[IO.File]::WriteAllText($launcher,'new launcher')
    Restore-MoonTransaction $tx @($dll,$record,$launcher)
    Check ((Get-MoonHash $dll) -eq $prior) 'DLL not restored'
    Check ((Get-MoonHash $record) -eq $priorRecord) 'Record not restored'
    Check (-not (Test-Path $launcher)) 'New file not removed'
    # Identical pre-existing adapter must not disappear on uninstall.
    $tx2=New-MoonTransaction $root @($dll)
    Restore-MoonTransaction $tx2 @($dll)
    Check ((Get-MoonHash $dll) -eq $prior) 'Identical original lost'
    # Corrupted backup is rejected before any target is changed.
    [IO.File]::WriteAllText((Join-Path $tx '0.bin'),'corrupt')
    [IO.File]::WriteAllText($dll,'current bytes');$current=Get-MoonHash $dll
    $rejected=$false;try { Restore-MoonTransaction $tx @($dll,$record,$launcher) } catch { $rejected=$true }
    Check $rejected 'Corrupt backup accepted';Check ((Get-MoonHash $dll) -eq $current) 'Corrupt restore mutated DLL'
    # Out-of-scope target is rejected independently of manifest contents.
    $rejected=$false;try { Restore-MoonTransaction $tx2 @($record) } catch { $rejected=$true }
    Check $rejected 'Out-of-scope restore accepted'
    function Get-CimInstance { return [pscustomobject]@{ExecutablePath=$null} }
    $rejected=$false;try { Assert-MoonClosed } catch { $rejected=$true }
    Check $rejected 'Unknown-path active game accepted'
    function Get-CimInstance { throw 'CIM unavailable' }
    $rejected=$false;try { Assert-MoonClosed } catch { $rejected=$true }
    Check $rejected 'Failed process query accepted'
    Write-Output 'PASS transaction restore, identical original, corruption, scope, running/unknown game guards'
} finally { Remove-Item -LiteralPath $root -Recurse -Force }
