# Download DataNodes con curl.exe (Windows 10+, nessun programma extra)
# Metti questo + output.txt (pulito) nella stessa cartella, poi:
#   powershell -STA -ExecutionPolicy Bypass -File .\download.ps1
$ErrorActionPreference = 'Continue'

# Console in UTF-8: niente caratteri strani nella barra
try {
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
    $OutputEncoding = [System.Text.Encoding]::UTF8
} catch { }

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

$urls = @(Get-Content -LiteralPath (Join-Path $PSScriptRoot 'output.txt') |
        Where-Object { $_ -match '^https://' })
$total = $urls.Count
Write-Host "Inizio: $total file, destinazione $destDir"
Write-Host ''

# Download in sequenza nella stessa finestra: una barra pulita per file.
# (Il parallelo a 4 finestre nascoste si vedeva male e curl si rifiutava
#  di mischiare resume + nome dall'header.)
for ($i = 0; $i -lt $total; $i++) {
    $url = $urls[$i]
    $done = $i + 1
    Write-Host "=== File $done di $total ==="
    # NB: -C (resume) non va con -J (nome dall'header): curl li rifiuta insieme.
    & curl.exe -L -J -O --retry 3 $url
    Write-Host ''
    Write-Progress -Activity "Download DataNodes ($done/$total)" `
        -Status "Salvato in $destDir" `
        -PercentComplete ([int]($done / $total * 100))
}
Write-Progress -Activity 'Download DataNodes' -Completed
Write-Host "Fatto ($total file). Controlla i .rar in $destDir"
