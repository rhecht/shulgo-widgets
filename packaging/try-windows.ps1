# Install each Windows installer, start it, uninstall it, and see that nothing is left. For a throwaway Windows machine:
#
#   pwsh packaging/try-windows.ps1 -Desktop "desktop\dist\ShulGo Setup 1.2.0.exe"
#   pwsh packaging/try-windows.ps1 -Tray ShulGo-Setup-Windows-7-8.exe
param([string]$Desktop, [string]$Tray)
$ErrorActionPreference = 'Stop'
$uninstallKeys = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*', 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Entry { Get-ItemProperty $uninstallKeys -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -like 'ShulGo*' } }
function Until($what, $seconds, [scriptblock]$true_) {
    for ($i = 0; $i -lt $seconds; $i++) { if (& $true_) { "ok: $what"; return }; Start-Sleep 1 }
    throw "FAILED: $what"
}
function In-Menu { Test-Path "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\ShulGo.lnk" }
function Remove-It {
    $e = Entry
    # NSIS copies the uninstaller elsewhere and returns at once, so what follows waits for the result instead.
    $exe = if ($e.QuietUninstallString -match '^"([^"]+)"') { $matches[1] } else { throw 'no uninstaller in Add or Remove Programs' }
    Start-Process $exe '/S' -Wait
    Until 'gone from Add or Remove Programs' 60 { -not (Entry) }
    Until 'gone from the Start menu' 10 { -not (In-Menu) }
    Until 'its folder is gone' 20 { -not (Test-Path $exe) }
}

if ($Desktop) {
    "== $Desktop"
    Start-Process $Desktop '/S' -Wait
    Until 'in Add or Remove Programs' 120 { Entry }
    Until 'in the Start menu' 10 { In-Menu }
    $program = Join-Path (Split-Path ((Entry).QuietUninstallString -replace '^"([^"]+)".*', '$1')) 'ShulGo.exe'
    Start-Process $program
    Start-Sleep 10
    Until 'it runs, and goes on running' 5 { (Get-Process ShulGo -ErrorAction SilentlyContinue).Count -ge 2 }
    Get-Process ShulGo | Stop-Process -Force
    Start-Sleep 2
    Remove-It
}

if ($Tray) {
    "== $Tray"
    # A copy that is already linked to a pretend ShulGo, so that the whole of it runs and not just the first question.
    New-Item -ItemType Directory -Force "$env:APPDATA\ShulGo" | Out-Null
    Set-Content "$env:APPDATA\ShulGo\tray.json" '{"place":"Lakewood, NJ","key":"sg_live_0000000000000000000000000000000000000000"}'
    $env:SHULGO_BASE = 'http://localhost:8099'
    $pretend = Start-Process node (Join-Path $PSScriptRoot '..\tools\pretend-shulgo.mjs') -PassThru -RedirectStandardOutput asked.txt

    Start-Process $Tray '/S' -Wait
    Until 'in Add or Remove Programs' 30 { Entry }
    Until 'in the Start menu' 10 { In-Menu }
    Until 'starts at login' 5 { (Get-ItemProperty $runKey).ShulGoTray }
    $script = Join-Path (Entry).InstallLocation 'shulgo-tray.ps1'
    $old = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
    & $old -NoProfile -ExecutionPolicy Bypass -File $script -Check
    if ($LASTEXITCODE) { throw 'FAILED: it could not reach the pretend ShulGo' }

    # The command the Start menu and the login entry run. Twice: the second asks the first to open its window, which looks today up.
    $words = '-STA', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$script`""
    $running = Start-Process $old $words -PassThru -RedirectStandardError errors.txt
    Until 'it asked for the next minyan' 60 { (Get-Content asked.txt -Raw) -match 'next\?q=Lakewood' }
    Until 'it kept the answer for when the network is down' 10 { (Get-Content "$env:APPDATA\ShulGo\tray.json" -Raw) -match '"last".*Cong. Example on Maple' }
    Start-Process $old $words -Wait
    Until 'starting it again opened the window, which looked today up' 30 { (Get-Content asked.txt -Raw) -match 'date=\d{4}-\d\d-\d\d&tefillah=next' }
    # Read off the window itself. The pretend ShulGo's last minyan of the day is at 11:45 PM in New York.
    Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
    function On-Screen {
        $every = [Windows.Automation.Condition]::TrueCondition
        $byName = New-Object Windows.Automation.PropertyCondition ([Windows.Automation.AutomationElement]::NameProperty), 'Find a minyan'
        $window = [Windows.Automation.AutomationElement]::RootElement.FindFirst('Children', $byName)
        if ($window) { $window.FindAll('Descendants', $every) | ForEach-Object { $_.Current.Name } }
    }
    try { Until 'the minyanim are in the window' 20 { (On-Screen) -match '\d+ minyan' } } catch { On-Screen; $missing = $_ }
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $size = [Windows.Forms.SystemInformation]::VirtualScreen
    $picture = New-Object Drawing.Bitmap $size.Width, $size.Height
    [Drawing.Graphics]::FromImage($picture).CopyFromScreen($size.Location, [Drawing.Point]::Empty, $size.Size)
    $picture.Save((Join-Path (Get-Location) 'windows-tray.png'))
    if ($missing) { throw $missing }
    if ($running.HasExited) { Get-Content errors.txt; throw 'FAILED: it stopped by itself' }
    if ((Get-Item errors.txt).Length) { Get-Content errors.txt; throw 'FAILED: it ran, with errors' }

    Remove-It
    Until 'the running copy stopped' 15 { $running.HasExited }
    Until 'no longer starts at login' 5 { -not (Get-ItemProperty $runKey -ErrorAction SilentlyContinue).ShulGoTray }
    if (-not (Test-Path "$env:APPDATA\ShulGo\tray.json")) { throw 'FAILED: a silent uninstall is meant to keep the settings' }
    Stop-Process $pretend
}
'Everything installed, ran, and came off again.'
