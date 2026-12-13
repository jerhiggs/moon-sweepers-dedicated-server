$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../installer/client-setup.ps1') -LibraryOnly
function Check($c,$m) { if (-not $c) { throw $m } }
$view=New-MoonSetupWindow
try {
    Check ($view.form.Text -match 'candidate') 'Candidate UI not labeled'
    Check ($view.server.Text -match '^\d{17}$') 'Missing editable snapshot ID'
    Check (-not $view.server.ReadOnly) 'Server ID must be editable'
    Check ($view.buttons.Count -eq 6) 'Expected detect/install/update/join/recover/uninstall controls'
    Check ($view.status.Text -match 'No game starts') 'Consent guidance missing'
    # Drive the REAL event handler and check failure is visible (no modal/hanging console).
    function Invoke-MoonSetup { throw 'INJECTED VISIBLE INSTALL FAILURE' }
    $view.form.Show()
    $view.buttons[1].PerformClick()
    Check ($view.status.Text -match 'INJECTED VISIBLE INSTALL FAILURE') ('Installation failure hidden: '+$view.status.Text)
    Check $view.buttons[1].Enabled 'Failed operation stranded disabled UI'
    Write-Output 'PASS Windows Forms controls and visible action failure'
} finally { $view.form.Close();$view.form.Dispose() }
