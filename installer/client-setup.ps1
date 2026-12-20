param([switch]$LibraryOnly)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$script:MoonPackageRoot=Split-Path -Parent $PSScriptRoot
. (Join-Path $script:MoonPackageRoot 'scripts/client-transaction.ps1')
function Get-MoonSetupIdentity { return Get-MoonPlayerIdentity }
function Assert-MoonSetupUser {
    $who=Get-MoonSetupIdentity
    if ($who.elevated) { throw 'Do not run this setup as administrator. Close it and open it normally from your own Windows desktop. Alternate administrator accounts would use the wrong Steam registration and desktop.' }
    if ($who.session -eq 0 -or -not $who.ownerMatches) { throw 'Open setup from the Steam player''s own Windows desktop, not a service, scheduled task, or another user account.' }
}
function Get-MoonSetupGame {
    try { return Get-MoonSteamInstall } catch {
        throw ('Steam/game discovery failed. Sign in to Steam as this Windows user and install your licensed Moon Sweepers 1.1.1. Exactly one registered installation is required; copied folders are not supported. Details: '+$_.Exception.Message)
    }
}
function Invoke-MoonSetupEngine {
    param($Action,$GamePath,$ServerId,$ShortcutPath,$Profile)
    $args=@{Action=$Action;GamePath=$GamePath}
    if ($ServerId) {$args.ServerId=$ServerId}
    if ($ShortcutPath) {$args.ShortcutPath=$ShortcutPath}
    if ($Profile) {$args.Profile=$Profile}
    & (Join-Path $script:MoonPackageRoot 'scripts/install-client.ps1') @args
}
function Invoke-MoonSetup {
    param([ValidateSet('Install','Shortcut','Recover','Uninstall','Launch')][string]$Action,[string]$ServerId='',[string]$ShortcutPath='',[switch]$Consent,[ValidateSet('','jeremy')][string]$Profile='')
    if ($Action -eq 'Launch' -and -not $Consent) { throw 'Joining requires explicit consent.' }
    if ($Action -in @('Install','Shortcut')) {
        if ($Profile -eq 'jeremy' -and $ServerId) {throw 'Choose automatic profile or explicit manual ID, not both.'}
        if ($Profile -ne 'jeremy' -and ($ServerId -notmatch '^\d{17}$' -or (([UInt64]::Parse($ServerId) -shr 52) -band 15) -notin 3,4)) { throw 'Enter the current 17-digit server ID supplied by your host. This is not a password.' }
    } elseif ($ServerId) { throw 'Save the target with Update shortcut first; joining uses the saved target.' }
    Assert-MoonSetupUser
    Assert-MoonClosed
    $registered=Get-MoonSetupGame
    if ($Action -in @('Install','Shortcut')) {
        $hash=(Get-FileHash -LiteralPath (Join-Path $registered.game 'GameAssembly.dll') -Algorithm SHA256).Hash
        if ($hash -ne 'f63f970255436884263318acca7ca5b41fa6257bd6a34f8109fd47131f803d00') { throw 'Unsupported game version. This experimental preview requires the licensed Moon Sweepers 1.1.1 build 27529147. No installation files were changed.' }
    }
    Invoke-MoonSetupEngine -Action $Action -GamePath $registered.game -ServerId $ServerId -ShortcutPath $ShortcutPath -Profile $Profile
}
function New-MoonSetupWindow {
    Add-Type -AssemblyName System.Windows.Forms,System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $form=New-Object Windows.Forms.Form
    $form.Text='Moon Sweepers Client Setup v0.2.1-client-preview.1 - experimental preview'
    $form.ClientSize=New-Object Drawing.Size(760,550)
    $form.StartPosition='CenterScreen';$form.FormBorderStyle='FixedDialog';$form.MaximizeBox=$false
    $form.Font=New-Object Drawing.Font('Segoe UI',10)
    $heading=New-Object Windows.Forms.Label
    $heading.SetBounds(20,16,720,60)
    $heading.Text="Install the client adapter for your licensed Moon Sweepers 1.1.1 (build 27529147).`r`nExperimental preview: licensed multiplayer has NOT been validated."
    $form.Controls.Add($heading)
    $path=New-Object Windows.Forms.TextBox
    $path.SetBounds(20,87,720,30);$path.ReadOnly=$true;$path.Text='Detect Steam to check your registered game.'
    $form.Controls.Add($path)
    $label=New-Object Windows.Forms.Label
    $label.SetBounds(20,132,710,22);$label.Text='Jeremy'+[char]0x2019+'s Moon Sweepers - automatic fresh server discovery'
    $form.Controls.Add($label)
    $server=New-Object Windows.Forms.TextBox
    $server.SetBounds(20,165,330,30);$server.MaxLength=17;$server.Text='';$server.Enabled=$false
    $form.Controls.Add($server)
    $manual=New-Object Windows.Forms.CheckBox
    $manual.SetBounds(370,165,370,30);$manual.Text='Advanced: explicit manual server ID'
    $manual.Add_CheckedChanged({param($sender,$e) $sender.FindForm().Tag.server.Enabled=$sender.Checked})
    $form.Controls.Add($manual)
    $notice=New-Object Windows.Forms.Label
    $notice.SetBounds(20,204,720,58)
    $notice.Text="Install creates a desktop Join shortcut; it does not start the game.`r`nYour password is prompted privately by the game adapter. Never enter it here."
    $form.Controls.Add($notice)
    $status=New-Object Windows.Forms.TextBox
    $status.SetBounds(20,358,720,126);$status.Multiline=$true;$status.ReadOnly=$true;$status.ScrollBars='Vertical'
    $status.Text='No game starts automatically. Saves and Steam Cloud settings are never changed by setup. Close Moon Sweepers normally before any action.'
    $form.Controls.Add($status)
    $footer=New-Object Windows.Forms.Label
    $footer.SetBounds(20,497,720,45)
    $footer.Text='Recover finishes an interrupted rollback. Uninstall undoes the latest install/upgrade; repeat to undo older owned versions. Backups are retained. Keep this EXE for maintenance.'
    $form.Controls.Add($footer)
    $view=[pscustomobject]@{form=$form;path=$path;server=$server;manual=$manual;status=$status;buttons=@();busy=$false}
    $form.Tag=$view
    $captions=@('Detect Steam','Install + shortcut','Update shortcut','Join now...','Recover','Uninstall / undo')
    $actions=@('Detect','Install','Shortcut','Launch','Recover','Uninstall')
    for ($i=0;$i -lt $captions.Count;$i++) {
        $button=New-Object Windows.Forms.Button
        $button.SetBounds((20+($i%3)*245),(276+[int][Math]::Floor($i/3)*38),230,32)
        $button.Text=$captions[$i];$button.Tag=$actions[$i]
        $button.Add_Click({param($sender,$eventArgs)
            $view=$sender.FindForm().Tag
            if ($view.busy) {return}
            $view.busy=$true
            foreach($b in $view.buttons){$b.Enabled=$false}
            $view.status.ForeColor=[Drawing.Color]::Black
            $view.status.Text='Working. Do not close setup until the action completes.'
            $view.form.Refresh()
            try {
                $action=[string]$sender.Tag
                if ($action -eq 'Detect') {
                    Assert-MoonSetupUser
                    $registered=Get-MoonSetupGame
                    $view.path.Text=$registered.game
                    $view.status.Text='Registered Steam game found. Install checks the exact supported game hash and refuses an active game or foreign adapter.'
                } elseif ($action -eq 'Launch') {
                    $choice=[Windows.Forms.MessageBox]::Show($view.form,'Join the selected server now? Automatic mode checks fresh server details on every join and never uses an old ID when unavailable. The game may update its own saves during play; setup never changes saves.','Confirm Join',[Windows.Forms.MessageBoxButtons]::YesNo,[Windows.Forms.MessageBoxIcon]::Question,[Windows.Forms.MessageBoxDefaultButton]::Button2)
                    if ($choice -eq [Windows.Forms.DialogResult]::Yes) {
                        if($view.manual.Checked){$null=Invoke-MoonSetup -Action Shortcut -ServerId $view.server.Text}
                        else{$null=Invoke-MoonSetup -Action Shortcut -Profile jeremy}
                        $view.status.Text=(@(Invoke-MoonSetup -Action Launch -Consent) -join "`r`n")
                    } else {$view.status.Text='Join cancelled. No game started and no target changed.'}
                } elseif ($action -in @('Install','Shortcut')) {
                    if($view.manual.Checked){$view.status.Text=(@(Invoke-MoonSetup -Action $action -ServerId $view.server.Text) -join "`r`n")}
                    else{$view.status.Text=(@(Invoke-MoonSetup -Action $action -Profile jeremy) -join "`r`n")}
                } else {
                    $view.status.Text=(@(Invoke-MoonSetup -Action $action) -join "`r`n")
                }
            } catch {
                $view.status.ForeColor=[Drawing.Color]::DarkRed
                $view.status.Text=('Action failed: '+$_.Exception.Message+"`r`nIf an interrupted transaction is reported, use Recover before retrying. For access denied, move the game using Steam to a writable library; do not run setup as another administrator.")
            } finally {
                $view.busy=$false
                foreach($b in $view.buttons){$b.Enabled=$true}
            }
        })
        $view.buttons+= $button;$form.Controls.Add($button)
    }
    $form.Add_FormClosing({param($sender,$e) if($sender.Tag.busy){$e.Cancel=$true}})
    return $view
}
if ($LibraryOnly) { return }
try {
    $view=New-MoonSetupWindow
    [void]$view.form.ShowDialog()
    $view.form.Dispose()
} catch {
    # Bootstrap also surfaces a nonzero PowerShell exit; never hide failure in a console.
    try { Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message,'Moon Sweepers setup failed') } catch {}
    exit 1
}

