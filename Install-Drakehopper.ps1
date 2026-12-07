<#
    Drakehopper Installer

    Download only this script and run it. It opens a small window, fetches the latest
    Drakehopper release from GitHub and installs Drakehopper.gha into your Grasshopper
    Libraries folder. No .NET SDK needed. See every file at:
    https://github.com/Stibbz/Drakehopper-GH/releases/latest

    Usage:  powershell -ExecutionPolicy Bypass -File .\Install-Drakehopper.ps1
#>

param(
    [string] $Repo = "Stibbz/Drakehopper-GH"
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

# Hide the console window so only the GUI shows.
try {
    Add-Type -Namespace Native -Name Win -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@
    $consoleHandle = [Native.Win]::GetConsoleWindow()
    if ($consoleHandle -ne [IntPtr]::Zero) { [void][Native.Win]::ShowWindow($consoleHandle, 0) }
} catch { }

$AssetName  = "Drakehopper.gha"
$LibsFolder = Join-Path $env:APPDATA "Grasshopper\Libraries"
$Target     = Join-Path $LibsFolder $AssetName
$Temp       = Join-Path $env:TEMP "Drakehopper.gha.download"

# ---- Window ----------------------------------------------------------------
$form = New-Object System.Windows.Forms.Form
$form.Text = "Drakehopper Installer"
$form.ClientSize = New-Object System.Drawing.Size(440, 190)
$form.StartPosition = "CenterScreen"
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$form.TopMost = $true

# Generated window icon in the SDX style (blue tile with a letter).
try {
    $bitmap = New-Object System.Drawing.Bitmap 32, 32
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $graphics.FillRectangle((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(34, 41, 51))), 0, 0, 32, 32)
    $graphics.FillRectangle((New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(0, 122, 204))), 2, 2, 28, 28)
    $letterFont = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
    $graphics.DrawString("D", $letterFont, [System.Drawing.Brushes]::White, 8, 5)
    $form.Icon = [System.Drawing.Icon]::FromHandle($bitmap.GetHicon())
} catch { }

$title = New-Object System.Windows.Forms.Label
$title.Text = "Drakehopper"
$title.Font = New-Object System.Drawing.Font("Segoe UI", 16, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = [System.Drawing.Color]::FromArgb(0, 122, 204)
$title.Location = New-Object System.Drawing.Point(20, 14)
$title.AutoSize = $true
$form.Controls.Add($title)

$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = "Grasshopper components installer"
$subtitle.ForeColor = [System.Drawing.Color]::Gray
$subtitle.Location = New-Object System.Drawing.Point(22, 46)
$subtitle.AutoSize = $true
$form.Controls.Add($subtitle)

$status = New-Object System.Windows.Forms.Label
$status.Location = New-Object System.Drawing.Point(22, 78)
$status.Size = New-Object System.Drawing.Size(396, 36)
$status.Text = "Starting..."
$form.Controls.Add($status)

$bar = New-Object System.Windows.Forms.ProgressBar
$bar.Location = New-Object System.Drawing.Point(22, 118)
$bar.Size = New-Object System.Drawing.Size(396, 18)
$bar.Style = "Marquee"
$form.Controls.Add($bar)

$button = New-Object System.Windows.Forms.Button
$button.Text = "Cancel"
$button.Size = New-Object System.Drawing.Size(90, 28)
$button.Location = New-Object System.Drawing.Point(328, 148)
$button.UseVisualStyleBackColor = $false
$button.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$button.FlatAppearance.BorderSize = 1
$button.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#007ACC")
$button.ForeColor = [System.Drawing.Color]::White
$button.FlatAppearance.BorderColor = [System.Drawing.ColorTranslator]::FromHtml("#007ACC")
$button.FlatAppearance.MouseOverBackColor = [System.Drawing.ColorTranslator]::FromHtml("#1084D8")
$button.FlatAppearance.MouseDownBackColor = [System.Drawing.ColorTranslator]::FromHtml("#006CBF")
$form.Controls.Add($button)

# ---- Theme (follows the Windows app light/dark setting) ----------------------
$isDark = $false
try {
    $themeKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
    $isDark = (Get-ItemPropertyValue -Path $themeKey -Name AppsUseLightTheme -ErrorAction Stop) -eq 0
} catch { }

if ($isDark) {
    $script:textColor = [System.Drawing.ColorTranslator]::FromHtml("#F0F0F0")
    $form.BackColor = [System.Drawing.ColorTranslator]::FromHtml("#202225")
    $subtitle.ForeColor = [System.Drawing.ColorTranslator]::FromHtml("#9AA0A6")
} else {
    $script:textColor = [System.Drawing.Color]::Black
    $form.BackColor = [System.Drawing.SystemColors]::Control
}
$status.ForeColor = $script:textColor

# Dark title bar (Windows 10 build 18985+ / Windows 11).
if ($isDark) {
    try {
        $dwmSignature = '[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);'
        Add-Type -Namespace Native -Name Dwm -MemberDefinition $dwmSignature
        $form.Add_HandleCreated({
            $useDark = 1
            [void][Native.Dwm]::DwmSetWindowAttribute($form.Handle, 20, [ref]$useDark, 4)
        })
    } catch { }
}

$script:cancelled = $false
$script:finished = $false
$button.Add_Click({
    if ($script:finished) { $form.Close() } else { $script:cancelled = $true }
})
$form.Add_FormClosing({ $script:cancelled = $true })

function Set-Status {
    param([string] $Text, [string] $Color = "")
    $status.Text = $Text
    $status.ForeColor = if ($Color) { [System.Drawing.Color]::FromName($Color) } else { $script:textColor }
    [System.Windows.Forms.Application]::DoEvents()
}

function Wait-Ui {
    param([int] $Milliseconds)
    $end = [DateTime]::UtcNow.AddMilliseconds($Milliseconds)
    while ([DateTime]::UtcNow -lt $end) {
        [System.Windows.Forms.Application]::DoEvents()
        Start-Sleep -Milliseconds 50
    }
}

function Complete {
    param([string] $Text, [string] $Color)
    $script:finished = $true
    $bar.Style = "Continuous"
    $bar.Value = if ($Color -eq "Green") { 100 } else { 0 }
    $button.Text = "Close"
    Set-Status $Text $Color
}

# The real condition for installing is that the .gha is not in use, so test the file itself.
# This also covers Rhino.Inside.Revit, where the file is held by Revit rather than Rhino.
function Test-TargetLocked {
    if (-not (Test-Path -LiteralPath $Target)) { return $false }
    try {
        $stream = [System.IO.File]::Open($Target, "Open", "ReadWrite", "None")
        $stream.Dispose()
        return $false
    } catch [System.IO.IOException] {
        return $true
    } catch {
        return $false
    }
}

# Names of processes that have the .gha loaded, for the message only.
function Get-LockingProcessNames {
    $names = foreach ($process in @(Get-Process -Name Rhino, Revit -ErrorAction SilentlyContinue)) {
        try {
            if ($process.Modules | Where-Object { $_.FileName -eq $Target }) { $process.ProcessName }
        } catch { }
    }
    @($names | Sort-Object -Unique)
}
# ---- Work ------------------------------------------------------------------
function Install-Drakehopper {
    if (Test-TargetLocked) {
        $names = Get-LockingProcessNames
        $who = if ($names.Count -gt 0) { $names -join " and " } else { "Rhino (or Revit if you use Rhino.Inside.Revit)" }
        Set-Status "Drakehopper.gha is in use. Close $who to continue." "DarkOrange"
        while (Test-TargetLocked) {
            if ($script:cancelled) { return }
            Wait-Ui 500
        }
    }
    Set-Status "Checking the latest release..."
    $release = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest" `
        -Headers @{ "User-Agent" = "Drakehopper-Installer" }
    $asset = $release.assets | Where-Object { $_.name -eq $AssetName } | Select-Object -First 1
    if (-not $asset) { throw "Release $($release.tag_name) has no $AssetName file." }
    if ($script:cancelled) { return }

    Set-Status "Downloading Drakehopper $($release.tag_name)..."
    $client = New-Object System.Net.WebClient
    $client.Headers.Add("User-Agent", "Drakehopper-Installer")
    try {
        $task = $client.DownloadFileTaskAsync($asset.browser_download_url, $Temp)
        while (-not $task.IsCompleted) {
            if ($script:cancelled) { $client.CancelAsync(); return }
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 50
        }
        if ($task.IsFaulted) { throw $task.Exception.GetBaseException() }
    } finally {
        $client.Dispose()
    }

    Set-Status "Installing..."
    New-Item -ItemType Directory -Force -Path $LibsFolder | Out-Null
    Move-Item $Temp $Target -Force
    Unblock-File $Target

    Complete "Drakehopper $($release.tag_name) installed.`nRestart Rhino to use it." "Green"
}

$form.Add_Shown({
    try {
        Install-Drakehopper
        if (-not $script:finished) {
            Complete "Cancelled. Nothing was changed." ""
        }
    } catch {
        Complete ("Failed: " + $_.Exception.Message) "Firebrick"
    } finally {
        Remove-Item $Temp -Force -ErrorAction SilentlyContinue
    }
})

[void]$form.ShowDialog()
