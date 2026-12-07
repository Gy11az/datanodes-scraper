# Download 76 parti DataNodes con curl.exe (Windows 10+, nessun programma extra)
# Metti questo + output.txt (pulito) nella stessa cartella (es. Downloads), poi:
#   powershell -ExecutionPolicy Bypass -File .\download.ps1
$ErrorActionPreference = 'Continue'
# Finestrella di scelta cartella (E:\Downloads pre-selezionata)
try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = 'Scegli la cartella dove salvare i .rar'
    $dialog.SelectedPath = 'E:\Downloads'
    if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK -and $dialog.SelectedPath) {
        $destDir = $dialog.SelectedPath
    } else {
        Write-Host 'Nessuna cartella scelta, uso E:\Downloads'
        $destDir = 'E:\Downloads'
    }
} catch {
    Write-Host 'Finestrella non disponibile, uso E:\Downloads'
    $destDir = 'E:\Downloads'
}
if (-not (Test-Path -LiteralPath $destDir)) {
    New-Item -ItemType Directory -Path $destDir -Force | Out-Null
}
Set-Location -LiteralPath $destDir
$urls = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'output.txt') |
        Where-Object { $_ -match '^https://' }
Write-Host "Trovati $($urls.Count) URL. Partenza (max 4 in parallelo)..."
$procs = @()
foreach ($url in $urls) {
    # NB: -C (continue-at/resume) non va con -J (nome dall'header):
    # curl li rifiuta insieme, quindi niente resume automatico.
    $p = Start-Process -FilePath 'curl.exe' `
        -ArgumentList @('-L', '-J', '-O', '--retry', '3', $url) `
        -PassThru -NoNewWindow
    $procs += $p
    if ($procs.Count -ge 4) { $procs | Wait-Process; $procs = @() }
}
if ($procs.Count) { $procs | Wait-Process }
Write-Host "Fatto. Controlla i .rar in questa cartella."
