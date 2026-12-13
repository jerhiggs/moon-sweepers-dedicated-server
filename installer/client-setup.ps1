param([switch]$LibraryOnly)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$script:MoonPackageRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $script:MoonPackageRoot 'scripts/client-transaction.ps1')
function Get-MoonSetupIdentity {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $principal=New-Object Security.Principal.WindowsPrincipal($identity)
    $session=(Get-Process -Id $PID).SessionId
    $owners=@(Get-CimInstance Win32_Process -Filter "Name='explorer.exe'" -ErrorAction Stop | Where-Object {$_.SessionId -eq $session} | ForEach-Object {
        $owner=Invoke-CimMethod -InputObject $_ -MethodName GetOwnerSid -ErrorAction Stop
        if ($owner.ReturnValue -eq 0) { $owner.Sid }
    })
    return [pscustomobject]@{elevated=$principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator);session=$session;ownerMatches=($owners.Count -gt 0 -and @($owners | Where-Object {$_ -ne $identity.User.Value}).Count -eq 0)}
}
function Assert-MoonSetupUser {
    $who=Get-MoonSetupIdentity
    if ($who.elevated) { throw 'Do not run this setup as administrator. Close it and open it normally from your own Windows desktop. Alternate administrator accounts would use the wrong Steam registration and desktop.' }
    if ($who.session -eq 0 -or -not $who.ownerMatches) { throw 'Open setup from the Steam player''s own Windows desktop, not a service, scheduled task, or another user account.' }
}
function Get-MoonSetupGame {
    try { return Get-MoonSteamInstall } catch {
        throw ('Steam/game discovery failed. Sign in to Steam as this Windows user and install your licensed Moon Sweepers 1.0.7. Exactly one registered installation is required; copied folders are not supported. Details: '+$_.Exception.Message)
    }
}
function Invoke-MoonSetupEngine {
    param($Action,$GamePath,$ServerId,$ShortcutPath)
    $args=@{Action=$Action;GamePath=$GamePath}
    if ($ServerId) {$args.ServerId=$ServerId}
    if ($ShortcutPath) {$args.ShortcutPath=$ShortcutPath}
    & (Join-Path $script:MoonPackageRoot 'scripts/install-client.ps1') @args
}
function Invoke-MoonSetup {
    param([ValidateSet('Install','Shortcut','Recover','Uninstall','Launch')][string]$Action,[string]$ServerId='',[string]$ShortcutPath='',[switch]$Consent)
    if ($Action -eq 'Launch' -and -not $Consent) { throw 'Joining requires explicit consent.' }
    if ($Action -in @('Install','Shortcut')) {
        if ($ServerId -notmatch '^\d{17}$' -or (([UInt64]::Parse($ServerId) -shr 52) -band 15) -notin 3,4) { throw 'Enter the current 17-digit server ID supplied by your host. This is not a password.' }
    } elseif ($ServerId) { throw 'Save the target with Update shortcut first; joining uses the saved target.' }
    Assert-MoonSetupUser
    Assert-MoonClosed
    $registered=Get-MoonSetupGame
    if ($Action -in @('Install','Shortcut','Launch')) {
        $hash=(Get-FileHash -LiteralPath (Join-Path $registered.game 'GameAssembly.dll') -Algorithm SHA256).Hash
        if ($hash -ne 'F76BD4F373CCE1A0CBFD9776AEC62C4CC3F81DB83AA64F4F889023C014744E59') { throw 'Unsupported game version. This candidate requires the licensed Moon Sweepers 1.0.7 build 27085255. No installation files were changed.' }
    }
    Invoke-MoonSetupEngine -Action $Action -GamePath $registered.game -ServerId $ServerId -ShortcutPath $ShortcutPath
}
if ($LibraryOnly) { return }
