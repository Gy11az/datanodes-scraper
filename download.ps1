# Download 76 parti DataNodes con curl.exe (Windows 10+, nessun programma extra)
# Metti questo + output.txt (pulito) nella stessa cartella (es. Downloads), poi:
#   powershell -ExecutionPolicy Bypass -File .\download.ps1
$ErrorActionPreference = 'Continue'
$urls = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'output.txt') |
        Where-Object { $_ -match '^https://' }
Write-Host "Trovati $($urls.Count) URL. Partenza (max 4 in parallelo)..."
$procs = @()
foreach ($url in $urls) {
    $p = Start-Process -FilePath 'curl.exe' `
        -ArgumentList @('-L', '-J', '-O', '-C', '-', '--retry', '3', $url) `
        -PassThru -NoNewWindow
    $procs += $p
    if ($procs.Count -ge 4) { $procs | Wait-Process; $procs = @() }
}
if ($procs.Count) { $procs | Wait-Process }
Write-Host "Fatto. Controlla i .rar in questa cartella."
