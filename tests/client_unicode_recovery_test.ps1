$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../scripts/client-transaction.ps1')
$root=Join-Path $env:TEMP ('Moon recovery '+[char]0x00e9+' '+[Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $root | Out-Null
$root=[IO.Path]::GetFullPath($root)
try {
 $targets=@('version.dll','moon-client-install.json','moon-client-launch.ps1','moon-client-transaction.ps1') | ForEach-Object {Join-Path $root $_}
 $tx=New-MoonTransaction $root $targets
 New-MoonRecovery $root $tx $targets
 $pending=Read-MoonRecovery $root
 if($pending.game_directory -ne $root){throw 'Unicode recovery identity changed'}
 Restore-MoonTransaction $pending.directory $pending.paths
 Write-Output 'PASS BOM-less UTF8 journal preserves Unicode recovery identity'
} finally {Remove-Item -LiteralPath $root -Recurse -Force}
