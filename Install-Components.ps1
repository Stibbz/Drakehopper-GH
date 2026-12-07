<#
Standalone installer: download only this script. It fetches the latest source from GitHub,
builds it, and installs the .gha (and any .ghuser) into %APPDATA%\Grasshopper.

Usage:  .\Install-Components.ps1 [-Branch main] [-RhinoDir "C:\Program Files\Rhino 8"]
Requires the .NET SDK and Rhino 8. Close Rhino first, otherwise a loaded .gha is locked.
#>
param(
    [string]$Repo = "Stibbz/Drakehopper-GH",
    [string]$Branch = "main",
    [string]$Configuration = "Release",
    [string]$RhinoDir = "C:\Program Files\Rhino 8"
)
$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    throw "The .NET SDK is required (https://dotnet.microsoft.com/download)."
}

$work = Join-Path $env:TEMP ("Drakehopper-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Force -Path $work | Out-Null
try {
    $zip = Join-Path $work "src.zip"
    Write-Host "Downloading https://github.com/$Repo ($Branch)..."
    Invoke-WebRequest "https://github.com/$Repo/archive/refs/heads/$Branch.zip" -OutFile $zip -UseBasicParsing
    Expand-Archive $zip -DestinationPath $work -Force
    $root = (Get-ChildItem $work -Directory | Select-Object -First 1).FullName

    Get-ChildItem $root -Recurse -Filter *.csproj | ForEach-Object {
        dotnet build $_.FullName -c $Configuration "-p:RhinoDir=$RhinoDir"
        if ($LASTEXITCODE -ne 0) { throw "Build failed: $($_.Name)" }
    }

    $libs = Join-Path $env:APPDATA "Grasshopper\Libraries"
    $userObjs = Join-Path $env:APPDATA "Grasshopper\UserObjects"
    New-Item -ItemType Directory -Force -Path $libs, $userObjs | Out-Null

    $gha = @(Get-ChildItem $root -Recurse -Filter *.gha |
        Where-Object { $_.FullName -match "\\bin\\$Configuration\\" })
    if (-not $gha) { throw "Build produced no .gha." }
    foreach ($f in $gha) {
        Copy-Item $f.FullName $libs -Force
        Write-Host "Installed $($f.Name) -> $libs"
    }
    Get-ChildItem $root -Recurse -Filter *.ghuser | ForEach-Object {
        Copy-Item $_.FullName $userObjs -Force
        Write-Host "Installed $($_.Name) -> $userObjs"
    }
    Write-Host "Done. Restart Rhino."
}
finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
