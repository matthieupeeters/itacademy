<#
.SYNOPSIS
    Starts the Data Explorer, including export from SQL Server, on http://localhost:8080.

.DESCRIPTION
    On first run this downloads sqlpage.exe, creates .env from .env.example and sets up
    a Python virtual environment for the exporter. Stop the server with Ctrl+C.

.EXAMPLE
    .\start.ps1

.EXAMPLE
    .\start.ps1 -Port 8081
#>
[CmdletBinding()]
param(
    [int]$Port = 8080
)

$ErrorActionPreference = 'Stop'
$SqlPageVersion = 'v0.48.0'
Set-Location $PSScriptRoot

# SQLPage
$sqlpage = Join-Path $PSScriptRoot 'sqlpage.exe'
if (-not (Test-Path $sqlpage)) {
    Write-Host "Downloading SQLPage $SqlPageVersion..." -ForegroundColor Cyan
    $zip = Join-Path ([IO.Path]::GetTempPath()) "sqlpage-$SqlPageVersion-windows.zip"
    Invoke-WebRequest "https://github.com/sqlpage/SQLPage/releases/download/$SqlPageVersion/sqlpage-windows.zip" -OutFile $zip -UseBasicParsing
    # Extract only the executable; the zip also contains a sample sqlpage\ config folder.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
        $entry = $archive.Entries | Where-Object FullName -eq 'sqlpage.exe'
        [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $sqlpage, $true)
    } finally {
        $archive.Dispose()
        Remove-Item $zip
    }
}

# SQL Server connection for the exporter
if (-not (Test-Path '.env')) {
    Copy-Item '.env.example' '.env'
    Write-Host 'Created .env from .env.example. Edit SQLSERVER_URL to export from another server.' -ForegroundColor Yellow
}

# Python environment for exporter\export.py
if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
    Write-Host 'Python not found. Install Python 3.10 or newer: winget install Python.Python.3.13' -ForegroundColor Red
    exit 1
}
if (-not (Test-Path '.venv')) {
    Write-Host 'Creating Python virtual environment...' -ForegroundColor Cyan
    python -m venv .venv
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}
& .venv\Scripts\python.exe -m pip install --quiet --disable-pip-version-check -r exporter\requirements.txt
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

# sqlpage.exec('python', ...) in export\*.sql must find the virtual environment's python.
$env:PATH = "$PSScriptRoot\.venv\Scripts;$env:PATH"
$env:LISTEN_ON = "127.0.0.1:$Port"

Write-Host "Starting on http://localhost:$Port (Ctrl+C to stop)" -ForegroundColor Green
& $sqlpage
