<#
.SYNOPSIS
    Runs all SQL scripts in the migrations folder against SQL Server, in file-name order.

.DESCRIPTION
    Stops at the first script that fails. The scripts are safe to rerun.
    Requires sqlcmd (winget install sqlcmd).

.EXAMPLE
    .\run-migrations.ps1

.EXAMPLE
    .\run-migrations.ps1 -Server 'myserver,1433' -User sa -Password 'secret'

.EXAMPLE
    .\run-migrations.ps1 -Server localhost -WindowsAuth
#>
[CmdletBinding()]
param(
    # Server and port. Quote it: an unquoted localhost,1433 is an array in PowerShell.
    [string]$Server = 'localhost,1433',

    [string]$User = 'sa',

    # Defaults to $env:SQLCMDPASSWORD, then to the local development password from the README.
    [string]$Password = $(if ($env:SQLCMDPASSWORD) { $env:SQLCMDPASSWORD } else { 'Dev_Passw0rd_2026' }),

    # Use Windows authentication instead of a SQL login (e.g. for a native install).
    [switch]$WindowsAuth
)

if (-not (Get-Command sqlcmd -ErrorAction SilentlyContinue)) {
    Write-Host 'sqlcmd not found. Install it with: winget install sqlcmd' -ForegroundColor Red
    exit 1
}

$scripts = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'migrations') -Filter '*.sql' | Sort-Object Name)
if ($scripts.Count -eq 0) {
    Write-Host 'No .sql files found in the migrations folder.' -ForegroundColor Yellow
    exit 0
}

# -C: trust the server certificate, -b: fail on errors, -f 65001: read files as UTF-8
$auth = if ($WindowsAuth) { @('-E') } else { @('-U', $User, '-P', $Password) }

foreach ($script in $scripts) {
    Write-Host "Running $($script.Name)" -ForegroundColor Cyan
    sqlcmd -S $Server @auth -C -b -f 65001 -i $script.FullName
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Failed: $($script.Name) (exit code $LASTEXITCODE)" -ForegroundColor Red
        exit $LASTEXITCODE
    }
}

Write-Host "All $($scripts.Count) migrations ran successfully." -ForegroundColor Green
