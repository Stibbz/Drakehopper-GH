<#
Standalone installer: download only this script and run it. It fetches the latest
Drakehopper release from GitHub and installs it into %APPDATA%\Grasshopper\Libraries.
No .NET SDK needed. Close Rhino first, otherwise a loaded .gha is locked.

Usage:  .\Install-Components.ps1 [-Repo Stibbz/Drakehopper-GH]
#>
param(
    [string]$Repo = "Stibbz/Drakehopper-GH"
)
$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (Get-Process Rhino -ErrorAction SilentlyContinue) {
    throw "Rhino is running. Close it and run this again."
}

Write-Host "Checking latest release of $Repo..."
$release = Invoke-RestMethod "https://api.github.com/repos/$Repo/releases/latest" `
    -Headers @{ "User-Agent" = "Drakehopper-Installer" }
$asset = $release.assets | Where-Object { $_.name -eq "Drakehopper.gha" } | Select-Object -First 1
if (-not $asset) { throw "Release $($release.tag_name) has no Drakehopper.gha asset." }

$libs = Join-Path $env:APPDATA "Grasshopper\Libraries"
New-Item -ItemType Directory -Force -Path $libs | Out-Null
$target = Join-Path $libs "Drakehopper.gha"

$temp = Join-Path $env:TEMP "Drakehopper.gha.download"
Invoke-WebRequest $asset.browser_download_url -OutFile $temp -UseBasicParsing
Move-Item $temp $target -Force
Unblock-File $target

Write-Host "Installed Drakehopper $($release.tag_name) -> $target"
Write-Host "Restart Rhino and Grasshopper."
