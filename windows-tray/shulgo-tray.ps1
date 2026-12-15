# ShulGo in the Windows notification area, for Windows 7 SP1, 8 and 8.1 (it works on 10 and 11 too).
#
# The machines the Electron app (../desktop) can't run on: Electron dropped them in 2023. Everything this needs is part
# of Windows 7 already: PowerShell 2.0 and .NET 3.5. So write it for those: no [pscustomobject], no -in, no $PSScriptRoot,
# no .Where(). Keep the byte order mark at the top of this file as well. Windows PowerShell reads a file without one
# in the old code page, where the last byte of a long dash is a quotation mark and ends the string it is in.
#
# People get this from shulgo-tray.nsi, which installs it, puts it in the Start menu, and takes it away again. By hand:
#
#   powershell -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File shulgo-tray.ps1
#
#   -Quit     tell the running copy to stop (the installer does this before it replaces or removes the files)
#   -Forget   delete the place and the key kept on this computer, and stop it opening at login
#   -Check    say what this computer has, and whether shulgo.com answers, without showing an icon
#
# Hover over the icon for the next minyan. Right-click it for the next few, and to find one today, tomorrow or on another
# day. The key comes from "Link this computer": a short code, typed at shulgo.com/link while signed in (RFC 8628, as in
# the other widgets). It is kept in %APPDATA%\ShulGo\tray.json. ShulGo is asked every 15 minutes and the countdown ticks
# here in between; when the network is down it says how old the times are.
#
# Windows 7 needs TLS 1.2 for shulgo.com: .NET Framework 4.5 or later, or the KB3140245 update.

param([switch]$Quit, [switch]$Forget, [switch]$Check)

$ErrorActionPreference = 'Stop'
$Version   = '1.2.0'
$Base      = if ($env:SHULGO_BASE) { $env:SHULGO_BASE } else { 'https://shulgo.com' }
$Dir       = Join-Path $env:APPDATA 'ShulGo'
$Settings  = Join-Path $Dir 'tray.json'
$Here      = Split-Path -Parent $MyInvocation.MyCommand.Path
$RunKey    = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$EveryMin  = 15
$DaysAhead = 30 # what /api/v1/next?date= answers

# ---- one copy at a time --------------------------------------------------------------------------------------------
# Two named events, so that another start of this file can talk to the copy that is running: "stop", or "show yourself".
$stopEvent = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::AutoReset, 'Local\ShulGoTrayStop')
$showEvent = New-Object Threading.EventWaitHandle($false, [Threading.EventResetMode]::AutoReset, 'Local\ShulGoTrayShow')
$mine      = $false
$only      = New-Object Threading.Mutex($true, 'Local\ShulGoTrayRunning', [ref]$mine)

if ($Quit -or $Forget) {
    if (-not $mine) {
        [void]$stopEvent.Set()
        try { [void]$only.WaitOne(8000) } catch { } # an abandoned mutex throws, and means it has stopped
    }
    if ($Forget) {
        if (Test-Path $Settings) { Remove-Item $Settings -Force }
        if ((Test-Path $Dir) -and -not (Get-ChildItem $Dir -Force)) { Remove-Item $Dir -Force }
        Remove-ItemProperty -Path $RunKey -Name 'ShulGoTray' -ErrorAction SilentlyContinue
    }
    exit 0
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Web.Extensions
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor 3072 } catch { } # TLS 1.2 where .NET has it
$json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$json.MaxJsonLength = 64MB # a whole day in a big community is far past the 2 MB it starts with

# ---- asking ShulGo ------------------------------------------------------------------------------------------------
function New-Ask($method, $path, $body, $key) {
    $r = [Net.WebRequest]::Create("$Base/api/v1/$path")
    $r.Method = $method
    $r.Timeout = 20000
    $r.ReadWriteTimeout = 20000
    $r.UserAgent = "ShulGo-Windows-Tray/$Version"
    $r.Accept = 'application/json'
    $r.AutomaticDecompression = [Net.DecompressionMethods]::GZip
    if ($key) { $r.Headers.Add('X-Api-Key', $key) }
    if ($body) {
        $bytes = [Text.Encoding]::UTF8.GetBytes($json.Serialize($body))
        $r.ContentType = 'application/json'
        $r.ContentLength = $bytes.Length
        $out = $r.GetRequestStream(); $out.Write($bytes, 0, $bytes.Length); $out.Close()
    }
    return $r
}
# What came back, as the JSON ShulGo sent. An error from ShulGo is JSON as well; only no answer at all throws.
function Read-Answer($r, $waiting) {
    try { $got = if ($waiting) { $r.EndGetResponse($waiting) } else { $r.GetResponse() } }
    catch {
        $e = $_.Exception
        while ($e -and -not ($e -is [Net.WebException])) { $e = $e.InnerException }
        if (-not $e -or -not $e.Response) { throw }
        $got = $e.Response
    }
    $reader = New-Object IO.StreamReader($got.GetResponseStream(), [Text.Encoding]::UTF8)
    try { return $json.DeserializeObject($reader.ReadToEnd()) } finally { $reader.Close(); $got.Close() }
}
function Web($method, $path, $body, $key) { return Read-Answer (New-Ask $method $path $body $key) $null }

# ---- what is kept on this computer --------------------------------------------------------------------------------
function Load-Settings {
    $kept = @{}
    if (Test-Path $Settings) {
        try { $was = $json.DeserializeObject([IO.File]::ReadAllText($Settings)); foreach ($k in @($was.Keys)) { $kept[$k] = $was[$k] } } catch { }
    }
    return $kept
}
function Save-Settings {
    if (-not (Test-Path $Dir)) { New-Item -ItemType Directory -Path $Dir | Out-Null }
    [IO.File]::WriteAllText($Settings, $json.Serialize($s))
}

# ---- the words ----------------------------------------------------------------------------------------------------
$us = [Globalization.CultureInfo]::InvariantCulture
function Iso($date) { return $date.ToString('yyyy-MM-dd', $us) }
function Day-Label($date) {
    $days = ($date.Date - (Get-Date).Date).Days
    if ($days -eq 0) { return 'Today' }
    if ($days -eq 1) { return 'Tomorrow' }
    return $date.ToString('ddd, MMM d', $us)
}
function Nothing-On($date, $tefillah) {
    $what = if ($tefillah -eq 'next') { 'minyanim' } else { Title $tefillah }
    $day = Day-Label $date
    if ($day -eq 'Today') { return "No more $what listed today" }
    if ($day -eq 'Tomorrow') { $day = 'tomorrow' }
    return "No $what listed for $day"
}
function Title($word) { return $us.TextInfo.ToTitleCase([string]$word) }
function Starts($m) { return [DateTime]::Parse($m['starts_at'], $us).ToUniversalTime() }
function Where-Is($m) {
    if ($m['shul']) { if ($m['shul']['display_name']) { return $m['shul']['display_name'] } else { return $m['shul']['name'] } }
    return 'a minyan forming nearby'
}
function Line($m) {
    $when = if ($m['display_time']) { $m['display_time'] } else { $m['local_time'] }
    return "$(Title $m['tefillah']) $when · $(Where-Is $m)"
}
function In-Minutes($m) {
    $mins = [int][Math]::Max(0, [Math]::Floor(((Starts $m) - (Get-Date).ToUniversalTime()).TotalMinutes))
    if ($mins -lt 1) { return 'now' }
    if ($mins -lt 60) { return "in $mins min" }
    return "in $([Math]::Floor($mins / 60)) hr $($mins % 60) min"
}
function How-Far($m) {
    $bits = @()
    if ($m['distance_miles'] -ne $null) { $bits += ('{0} mi' -f ([double]$m['distance_miles']).ToString('0.#', $us)) }
    if ($m['travel_min'] -ne $null) { if ($m['travel_walk']) { $bits += "$($m['travel_min']) min walk" } else { $bits += "about $($m['travel_min']) min drive" } }
    return ($bits -join ' · ')
}
function Notes($m) {
    $bits = @()
    if ($m['nusach']) { $bits += $m['nusach'] }
    if ($m['shul'] -and $m['shul']['venue_label']) { $bits += $m['shul']['venue_label'] }
    if ($m['status'] -and $m['status'] -ne 'scheduled') { $bits += (Title $m['status']) }
    if ($m['notes']) { $bits += $m['notes'] }
    return ($bits -join ' · ')
}
function Directions($m) {
    $to = $null
    if ($m['shul'] -and $m['shul']['location']) { $to = ([double]$m['shul']['location']['lat']).ToString($us) + ',' + ([double]$m['shul']['location']['lng']).ToString($us) }
    elseif ($m['live']) { $to = $m['live']['directions'] }
    if ($to) { return 'https://www.google.com/maps/dir/?api=1&destination=' + [Uri]::EscapeDataString($to) }
    return $null
}
function Place-Query {
    if ($s['place'] -match '^\s*(-?\d+(\.\d+)?)\s*,\s*(-?\d+(\.\d+)?)\s*$') { return "lat=$($matches[1])&lng=$($matches[3])" }
    return 'q=' + [Uri]::EscapeDataString($s['place'])
}
# Only ever a web address: Start-Process runs whatever it is handed.
function Open-Page($url) { if ([string]$url -match '^https?://') { try { Start-Process $url } catch { } } }

if ($Check) {
    "ShulGo for Windows (tray) $Version"
    "PowerShell $($PSVersionTable.PSVersion), .NET $([Environment]::Version), $([Environment]::OSVersion.VersionString)"
    try { $a = Web 'GET' 'next?q=Lakewood%2C%20NJ' $null $null; "$Base answered" } catch { "$Base did not answer: $($_.Exception.Message)"; exit 1 }
    exit 0
}

# Already running: ask that copy to show itself, which is what somebody clicking the Start menu entry again expects.
if (-not $mine) { [void]$showEvent.Set(); exit 0 }

[Windows.Forms.Application]::EnableVisualStyles()
[void][Reflection.Assembly]::LoadWithPartialName('Microsoft.VisualBasic')
$s = Load-Settings

# ---- the icon -----------------------------------------------------------------------------------------------------
$icon = New-Object Windows.Forms.NotifyIcon
$iconFile = Join-Path $Here 'shulgo.ico'
if (Test-Path $iconFile) { $picture = New-Object Drawing.Icon($iconFile) }
else {
    $bmp = New-Object Drawing.Bitmap 16, 16
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = 'AntiAlias'
    $g.FillEllipse((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(29, 78, 216))), 0, 0, 15, 15)
    $g.DrawString('S', (New-Object Drawing.Font('Segoe UI', 8, [Drawing.FontStyle]::Bold)), [Drawing.Brushes]::White, 2.5, 0.5)
    $picture = [Drawing.Icon]::FromHandle($bmp.GetHicon())
}
$icon.Icon = $picture
$icon.Text = 'ShulGo'
$icon.Visible = $true
$menu = New-Object Windows.Forms.ContextMenu
$icon.ContextMenu = $menu
$state = @{ items = @(); label = ''; fetched = $null; error = $null; linkNext = $null }

function Fetch {
    if (-not $s['key'] -or -not $s['place']) { return }
    try {
        $r = Web 'GET' "next?$(Place-Query)&window=240" $null $s['key']
        if ($r['error']) {
            $state.error = $r['error']['message']
            # The key was taken back on the website. Say "link this computer" rather than fail every 15 minutes.
            if (@('invalid_key', 'revoked_key', 'unauthorized', 'missing_key') -contains $r['error']['code']) { $s.Remove('key'); Save-Settings }
            return
        }
        # Straight from the answer, not through a pipeline: that wraps each one in an object of PowerShell's own, which the
        # serializer can't write ("circular reference"), and the last answer would never be kept.
        $state.items   = $r['data']
        $state.label   = if ($r['meta']['location']) { $r['meta']['location']['label'] } else { $s['place'] }
        $state.fetched = Get-Date
        $state.error   = $null
        $s['last'] = @{ items = $state.items; label = $state.label; fetched = $state.fetched.ToString('o') }; Save-Settings
    } catch {
        $state.error = "Couldn't reach ShulGo"
        if (-not $state.fetched -and $s['last']) { $state.items = $s['last']['items']; $state.label = $s['last']['label']; $state.fetched = [DateTime]::Parse($s['last']['fetched']) }
    }
}

# ---- linking this computer ----------------------------------------------------------------------------------------
# The waiting goes on behind the icon, not in a window: approving can take an administrator a day or two, and the code
# is kept, so switching the computer off in between loses nothing.
function Start-Linking {
    try {
        $r = Web 'POST' 'device/code' @{ client_name = 'ShulGo for Windows (tray)'; device_name = $env:COMPUTERNAME } $null
        if ($r['error']) { throw $r['error']['message'] }
        $d = $r['data']
        $s['linking'] = @{ device = $d['device_code']; code = $d['user_code']; page = $d['verification_uri']; every = [Math]::Max(5, [int]$d['interval']) }
        Save-Settings
        Show-Code
    } catch { [void][Windows.Forms.MessageBox]::Show("Couldn't start linking.`n`n$($_.Exception.Message)", 'ShulGo') }
    Show-Menu
}
function Show-Code {
    $l = $s['linking']
    $state.linkNext = (Get-Date).AddSeconds([int]$l['every'])
    $go = [Windows.Forms.MessageBox]::Show("Your code is:`n`n        $($l['code'])`n`nSign in to ShulGo at $($l['page']) and type it there. ShulGo will notice by itself, even if you close this.`n`nOpen that page now?", 'Link this computer to ShulGo', 'YesNo', 'Information')
    if ($go -eq 'Yes') { Open-Page $l['page'] }
}
function Poll-Linking {
    $l = $s['linking']
    try { $t = Web 'POST' 'device/token' @{ device_code = $l['device'] } $null }
    catch { $state.linkNext = (Get-Date).AddSeconds(30); return } # a dropped connection is not a "no"
    if ($t['data'] -and $t['data']['api_key']) {
        $s['key'] = $t['data']['api_key']; $s.Remove('linking'); Save-Settings
        $icon.ShowBalloonTip(5000, 'ShulGo', 'This computer is linked.', 'Info')
        Fetch; Show-Menu
        return
    }
    $why = if ($t['error']) { $t['error']['code'] } else { '' }
    if ($why -eq 'slow_down') { $l['every'] = [int]$l['every'] + 5 }
    elseif ($why -and $why -ne 'authorization_pending') {
        $s.Remove('linking'); Save-Settings; Show-Menu
        $icon.ShowBalloonTip(8000, 'ShulGo', "This computer wasn't linked: $($t['error']['message'])", 'Warning')
        return
    }
    $state.linkNext = (Get-Date).AddSeconds([int]$l['every'])
}
function Change-Place {
    $p = [Microsoft.VisualBasic.Interaction]::InputBox('Your town, neighbourhood or zip code:', 'ShulGo', [string]$s['place'])
    if (-not $p) { return $false }
    $s['place'] = $p; $s.Remove('last'); Save-Settings
    $state.items = @(); $state.fetched = $null; $state.label = $p
    return $true
}

# ---- find a minyan: today, tomorrow, or a day on the calendar -----------------------------------------------------
$find = @{ form = $null; ask = $null; waiting = $null; rows = @() }
$Tefillos = @('next', 'shacharis', 'mincha', 'maariv')

function Show-Find($date, $pick) {
    if ($find.form -eq $null) { Build-Find }
    $find.form.Show(); $find.form.WindowState = 'Normal'; $find.form.Activate()
    if ($find.calendar.SelectionStart.Date -eq $date.Date) { Look } else { $find.calendar.SetDate($date) } # moving it looks
    if ($pick) { [void]$find.calendar.Focus() }
}
function Build-Find {
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Find a minyan'
    $f.Icon = $picture
    $f.Font = [Drawing.SystemFonts]::MessageBoxFont
    $f.AutoScaleMode = 'Font'
    $f.StartPosition = 'CenterScreen'
    $f.KeyPreview = $true

    $grid = New-Object Windows.Forms.TableLayoutPanel
    $grid.Dock = 'Fill'; $grid.ColumnCount = 2; $grid.RowCount = 1
    $grid.Padding = New-Object Windows.Forms.Padding 10
    [void]$grid.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle 'AutoSize'))
    [void]$grid.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle 'Percent', 100))

    $left = New-Object Windows.Forms.FlowLayoutPanel
    $left.FlowDirection = 'TopDown'; $left.AutoSize = $true; $left.WrapContents = $false
    $quick = New-Object Windows.Forms.FlowLayoutPanel
    $quick.AutoSize = $true; $quick.WrapContents = $false; $quick.Margin = New-Object Windows.Forms.Padding 0
    $today = New-Object Windows.Forms.Button; $today.Text = 'Today'; $today.AutoSize = $true
    $today.add_Click({ Show-Find (Get-Date) $false })
    $tomorrow = New-Object Windows.Forms.Button; $tomorrow.Text = 'Tomorrow'; $tomorrow.AutoSize = $true
    $tomorrow.add_Click({ Show-Find (Get-Date).AddDays(1) $false })
    $quick.Controls.AddRange(@($today, $tomorrow))

    $cal = New-Object Windows.Forms.MonthCalendar
    $cal.MaxSelectionCount = 1
    $cal.MinDate = (Get-Date).Date
    $cal.MaxDate = (Get-Date).Date.AddDays($DaysAhead)
    $cal.add_DateChanged({ Look })

    $which = New-Object Windows.Forms.ComboBox
    $which.DropDownStyle = 'DropDownList'
    $which.Width = 170
    $which.Items.AddRange(@('Every tefillah', 'Shacharis', 'Mincha', 'Maariv'))
    $which.SelectedIndex = 0
    $which.add_SelectedIndexChanged({ Look })
    $left.Controls.AddRange(@($quick, $cal, $which))

    $right = New-Object Windows.Forms.TableLayoutPanel
    $right.Dock = 'Fill'; $right.ColumnCount = 1; $right.RowCount = 3
    [void]$right.RowStyles.Add((New-Object Windows.Forms.RowStyle 'AutoSize'))
    [void]$right.RowStyles.Add((New-Object Windows.Forms.RowStyle 'Percent', 100))
    [void]$right.RowStyles.Add((New-Object Windows.Forms.RowStyle 'AutoSize'))
    $says = New-Object Windows.Forms.Label
    $says.AutoSize = $true; $says.Margin = New-Object Windows.Forms.Padding 3, 6, 3, 6
    $says.Font = New-Object Drawing.Font($f.Font, [Drawing.FontStyle]::Bold)

    $list = New-Object Windows.Forms.ListView
    $list.View = 'Details'; $list.FullRowSelect = $true; $list.MultiSelect = $false; $list.HideSelection = $false
    $list.Dock = 'Fill'
    foreach ($c in @(@('Time', 75), @('Tefillah', 75), @('Where', 230), @('How far', 170), @('Note', 130))) { [void]$list.Columns.Add($c[0], $c[1]) }
    $list.add_SelectedIndexChanged({ Find-Buttons })
    $list.add_DoubleClick({ $m = Picked; if ($m -and $m['shul']) { Open-Page $m['shul']['url'] } })

    $buttons = New-Object Windows.Forms.FlowLayoutPanel
    $buttons.FlowDirection = 'RightToLeft'; $buttons.AutoSize = $true; $buttons.Dock = 'Fill'
    $close = New-Object Windows.Forms.Button; $close.Text = 'Close'; $close.AutoSize = $true
    $close.add_Click({ $find.form.Close() })
    $shul = New-Object Windows.Forms.Button; $shul.Text = 'This shul'; $shul.AutoSize = $true
    $shul.add_Click({ $m = Picked; if ($m -and $m['shul']) { Open-Page $m['shul']['url'] } })
    $way = New-Object Windows.Forms.Button; $way.Text = 'Directions'; $way.AutoSize = $true
    $way.add_Click({ $m = Picked; if ($m) { Open-Page (Directions $m) } })
    $buttons.Controls.AddRange(@($close, $shul, $way))

    $right.Controls.Add($says, 0, 0); $right.Controls.Add($list, 0, 1); $right.Controls.Add($buttons, 0, 2)
    $grid.Controls.Add($left, 0, 0); $grid.Controls.Add($right, 1, 0)
    $f.Controls.Add($grid)
    $f.ClientSize = New-Object Drawing.Size 980, 420
    $f.CancelButton = $close
    $f.add_FormClosed({ $find.form = $null; $find.ask = $null; $find.waiting = $null; $hurry.Stop() })
    $find.form = $f; $find.calendar = $cal; $find.which = $which; $find.says = $says; $find.list = $list; $find.shul = $shul; $find.way = $way
    Find-Buttons
}
function Picked {
    if ($find.list.SelectedIndices.Count -eq 0) { return $null }
    return $find.rows[$find.list.SelectedIndices[0]]
}
function Find-Buttons {
    $m = Picked
    $find.shul.Enabled = [bool]($m -and $m['shul'] -and $m['shul']['url'])
    $find.way.Enabled  = [bool]($m -and (Directions $m))
}
# Ask, and go on drawing the window meanwhile: $hurry looks ten times a second whether the answer is in. A day picked
# while an earlier one is still on its way simply replaces it.
function Look {
    $day = $find.calendar.SelectionStart.Date
    $find.rows = @(); $find.list.Items.Clear(); Find-Buttons
    $find.ask = $null; $find.waiting = $null
    if (-not $s['key']) { $find.says.Text = "This computer isn't linked yet. Right-click the ShulGo icon and choose `"Link this computer`"."; return }
    $find.day = $day
    $find.tefillah = $Tefillos[$find.which.SelectedIndex]
    $find.says.Text = "$(Day-Label $day) · Looking…"
    try {
        $find.ask = New-Ask 'GET' "next?$(Place-Query)&date=$(Iso $day)&tefillah=$($find.tefillah)" $null $s['key']
        $find.waiting = $find.ask.BeginGetResponse($null, $null)
        $find.until = (Get-Date).AddSeconds(25) # BeginGetResponse pays no attention to Timeout
        $hurry.Start()
    } catch { $find.says.Text = "$(Day-Label $day) · Couldn't reach ShulGo" }
}
function Looked {
    $ask = $find.ask; $waiting = $find.waiting; $day = $find.day
    $find.ask = $null; $find.waiting = $null; $hurry.Stop()
    try { $r = Read-Answer $ask $waiting } catch { $find.says.Text = "$(Day-Label $day) · Couldn't reach ShulGo"; return }
    if ($r['error']) { $find.says.Text = "$(Day-Label $day) · $($r['error']['message'])"; return }
    # An older ShulGo doesn't know &date= and answers with the next hour. Never call that Tuesday.
    if ($r['meta']['date'] -ne (Iso $day)) { $find.says.Text = "$(Day-Label $day) · ShulGo couldn't look that day up."; return }
    $from = (Get-Date).ToUniversalTime().AddMinutes(-1)
    $find.rows = @($r['data'] | Where-Object { $_ -and (Starts $_) -gt $from })
    $find.list.BeginUpdate()
    foreach ($m in $find.rows) {
        $row = New-Object Windows.Forms.ListViewItem ([string]$m['display_time'])
        foreach ($cell in @((Title $m['tefillah']), (Where-Is $m), (How-Far $m), (Notes $m))) { [void]$row.SubItems.Add([string]$cell) }
        [void]$find.list.Items.Add($row)
    }
    $find.list.EndUpdate()
    $n = $find.rows.Count
    $find.says.Text = if ($n -eq 0) { Nothing-On $day $find.tefillah } elseif ($n -eq 1) { "$(Day-Label $day) · 1 minyan" } else { "$(Day-Label $day) · $n minyanim" }
}
$hurry = New-Object Windows.Forms.Timer
$hurry.Interval = 100
$hurry.add_Tick({
    if (-not $find.waiting) { $hurry.Stop(); return }
    if ($find.waiting.IsCompleted) { Looked; return }
    if ((Get-Date) -gt $find.until) { $find.ask.Abort(); $find.ask = $null; $find.waiting = $null; $hurry.Stop(); $find.says.Text = "$(Day-Label $find.day) · Couldn't reach ShulGo" }
})

# ---- the menu -----------------------------------------------------------------------------------------------------
function Opens-At-Login { return [bool](Get-ItemProperty -Path $RunKey -Name 'ShulGoTray' -ErrorAction SilentlyContinue) }
function Show-Menu {
    $now  = (Get-Date).ToUniversalTime()
    $next = @($state.items | Where-Object { $_ -and ($_['shul'] -or $_['live']) -and (Starts $_) -gt $now })
    if (-not $s['key']) { $tip = 'ShulGo: link this computer' }
    elseif ($next.Count -gt 0) { $tip = "$(Line $next[0]) ($(In-Minutes $next[0]))" }
    elseif ($state.fetched) { $tip = 'No minyan in the next few hours nearby' } else { $tip = 'ShulGo: no times yet' }
    if ($state.error -and $state.fetched) { $tip = "$([int]((Get-Date) - $state.fetched).TotalMinutes) min old · $tip" }
    $icon.Text = if ($tip.Length -gt 63) { $tip.Substring(0, 62) + '…' } else { $tip } # 63 is all Windows takes

    $menu.MenuItems.Clear()
    if (-not $s['key']) {
        if ($s['linking']) { [void]$menu.MenuItems.Add("Your code: $($s['linking']['code'])", { Show-Code }) }
        else { [void]$menu.MenuItems.Add('Link this computer…', { Start-Linking }) }
    } else {
        $head = $menu.MenuItems.Add("Near $($state.label)"); $head.Enabled = $false
        foreach ($m in ($next | Select-Object -First 6)) {
            $it = $menu.MenuItems.Add("$((Line $m).Replace('&', '&&'))  ($(In-Minutes $m))")
            $it.Tag = if ($m['shul']) { $m['shul']['url'] } else { "$Base/next" }
            $it.add_Click({ param($o) Open-Page $o.Tag })
        }
        if ($state.fetched -and $next.Count -eq 0) { $none = $menu.MenuItems.Add('No minyan in the next few hours'); $none.Enabled = $false }
        if ($state.error) { $e = $menu.MenuItems.Add($state.error); $e.Enabled = $false }
        [void]$menu.MenuItems.Add('-')
        $look = $menu.MenuItems.Add('Find a minyan')
        [void]$look.MenuItems.Add('Today', { Show-Find (Get-Date) $false })
        [void]$look.MenuItems.Add('Tomorrow', { Show-Find (Get-Date).AddDays(1) $false })
        [void]$look.MenuItems.Add('Pick a day…', { Show-Find (Get-Date) $true })
        [void]$menu.MenuItems.Add('Refresh now', { Fetch; Show-Menu })
    }
    [void]$menu.MenuItems.Add('-')
    [void]$menu.MenuItems.Add('Open ShulGo', { Open-Page "$Base/next" })
    [void]$menu.MenuItems.Add('Change place…', { if (Change-Place) { Fetch; Show-Menu } })
    $remover = Join-Path $Here 'Uninstall ShulGo.exe'
    if (Test-Path $remover) { # only an installed copy has somewhere lasting to start from
        $login = $menu.MenuItems.Add('Open at login', {
            if (Opens-At-Login) { Remove-ItemProperty -Path $RunKey -Name 'ShulGoTray' }
            else { Set-ItemProperty -Path $RunKey -Name 'ShulGoTray' -Value ('"' + (Join-Path $PSHOME 'powershell.exe') + '" -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + (Join-Path $Here 'shulgo-tray.ps1') + '"') }
            Show-Menu
        })
        $login.Checked = Opens-At-Login
        [void]$menu.MenuItems.Add('Remove ShulGo from this computer…', { Start-Process (Join-Path $Here 'Uninstall ShulGo.exe') })
    }
    [void]$menu.MenuItems.Add('-')
    [void]$menu.MenuItems.Add('Quit', { Stop-Tray })
}
function Stop-Tray { $icon.Visible = $false; [Windows.Forms.Application]::Exit() }

$icon.add_MouseClick({ param($o, $e) if ($e.Button -eq 'Left') { if ($s['key']) { Show-Find (Get-Date) $false } elseif ($s['linking']) { Show-Code } else { Start-Linking } } })

# Every second: has another copy asked for something, and is it time to ask about the code? Every minute: the countdown.
$beat = New-Object Windows.Forms.Timer
$beat.Interval = 1000
$seconds = 0
$beat.add_Tick({
    if ($stopEvent.WaitOne(0)) { Stop-Tray; return }
    if ($showEvent.WaitOne(0)) { if ($s['key']) { Show-Find (Get-Date) $false } else { $icon.ShowBalloonTip(5000, 'ShulGo', 'ShulGo is here. Right-click this icon.', 'Info') } }
    if ($s['linking'] -and $state.linkNext -and (Get-Date) -ge $state.linkNext) { $state.linkNext = $null; Poll-Linking }
    $script:seconds++
    if ($script:seconds % ($EveryMin * 60) -eq 0) { Fetch }
    if ($script:seconds % 60 -eq 0) { Show-Menu }
})

if (-not $s['place'] -and -not (Change-Place)) { $icon.Visible = $false; exit 0 }
$state.label = $s['place']
if ($s['linking']) { $state.linkNext = Get-Date }
Fetch
Show-Menu
$beat.Start()
if (-not $s['key'] -and -not $s['linking']) { Start-Linking }
[Windows.Forms.Application]::Run()
$icon.Dispose()
