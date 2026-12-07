<#
    Drakehopper Installer

    Download only this script and run it. It fetches the latest Drakehopper release from
    GitHub and installs Drakehopper.gha into your Grasshopper Libraries folder.
    No .NET SDK needed. See every file at:
    https://github.com/Stibbz/Drakehopper-GH/releases/latest

    Usage:  powershell -ExecutionPolicy Bypass -File .\Install-Components.ps1
#>

param(
    [string] $Repo = "Stibbz/Drakehopper-GH"
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$AssetName  = "Drakehopper.gha"
$LibsFolder = Join-Path $env:APPDATA "Grasshopper\Libraries"
$Target     = Join-Path $LibsFolder $AssetName

function Write-Step {
    param([string] $Message, [string] $Status = "info")
    $color = switch ($Status) {
        "ok"    { "Green" }
        "warn"  { "Yellow" }
        "error" { "Red" }
        default { "Gray" }
    }
    $prefix = switch ($Status) {
        "ok"    { "[ OK ]" }
        "warn"  { "[WARN]" }
        "error" { "[FAIL]" }
        default { "[ .. ]" }
    }
    Write-Host "$prefix $Message" -ForegroundColor $color
}

function Wait-ForExit {
    # Keep the window open when launched by double-click or right-click > Run.
    try {
        if (-not [Console]::IsInputRedirected) {
            Write-Host ""
            Write-Host "Press Enter to exit." -ForegroundColor DarkGray
            [void][Console]::ReadLine()
        }
    } catch { }
}

function Get-InstalledVersion {
    if (-not (Test-Path -LiteralPath $Target)) { return $null }
    try { return (Get-Item -LiteralPath $Target).VersionInfo.ProductVersion } catch { return $null }
}

Write-Host ""
Write-Host "Drakehopper Installer" -ForegroundColor Cyan
Write-Host "Grasshopper components by Stibbz" -ForegroundColor White
Write-Host ("-" * 40) -ForegroundColor DarkGray

$exitCode = 0
$temp = Join-Path $env:TEMP "Drakehopper.gha.download"
try {
    if (Get-Process -Name Rhino -ErrorAction SilentlyContinue) {
        Write-Step "Rhino is running. Close it first; a loaded .gha is locked." "warn"
        Write-Host "       Waiting for Rhino to close... (Ctrl+C to cancel)" -ForegroundColor DarkGray
        while (Get-Process -Name Rhino -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 2 }
        Write-Step "Rhino closed." "ok"
    }

    Write-Step "Checking latest release of $Repo"
    $release = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest" `
        -Headers @{ "User-Agent" = "Drakehopper-Installer" }
    $asset = $release.assets | Where-Object { $_.name -eq $AssetName } | Select-Object -First 1
    if (-not $asset) { throw "Release $($release.tag_name) has no $AssetName asset." }
    Write-Step "Latest version: $($release.tag_name)" "ok"

    $installed = Get-InstalledVersion
    if ($installed) { Write-Step "Currently installed: $installed" }
    else            { Write-Step "Not installed yet" }

    Write-Step "Downloading $AssetName"
    Invoke-WebRequest $asset.browser_download_url -OutFile $temp -UseBasicParsing

    New-Item -ItemType Directory -Force -Path $LibsFolder | Out-Null
    Move-Item $temp $Target -Force
    Unblock-File $Target
    Write-Step "Installed to $Target" "ok"

    Write-Host ""
    Write-Host "Done. Restart Rhino and Grasshopper." -ForegroundColor Green
}
catch {
    Write-Step $_.Exception.Message "error"
    $exitCode = 1
}
finally {
    Remove-Item $temp -Force -ErrorAction SilentlyContinue
}

Wait-ForExit
exit $exitCode
