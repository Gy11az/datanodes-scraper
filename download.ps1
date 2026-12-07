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

# --- Test di velocità su una connessione sola (primi 100 MB del primo file) ---
# Se una connessione riempie la linea (~500 Mbit) il collo sei tu: 1 alla volta.
# Altrimenti e' il provider ad avere un limite per connessione: si parallelizza.
$lineMbps = 500   # la tua linea in Mbit/s (aggiorna se cambia)
$testBytes = 104857600  # 100 MB di test
$testFile = Join-Path $destDir '_speedtest.tmp'
$par = 2
if ($total -gt 0) {
    Write-Host 'Misuro la velocita singola (100 MB)...'
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    & curl.exe -s -L -o $testFile -r "0-$($testBytes - 1)" $urls[0]
    $sw.Stop()
    $sec = $sw.Elapsed.TotalSeconds
    $actual = 0
    if (Test-Path -LiteralPath $testFile) {
        $actual = (Get-Item -LiteralPath $testFile).Length
        Remove-Item -LiteralPath $testFile -Force -ErrorAction SilentlyContinue
    }
    if ($sec -gt 0 -and $actual -gt 0) {
        $mbps = [int]($actual * 8 / $sec / 1000000)
        Write-Host "Risultato: $mbps Mbit/s su una connessione (linea dichiarata $lineMbps)"
        if ($mbps -ge ([int]($lineMbps * 0.7))) {
            $par = 1
            Write-Host 'Sei tu il collo (una connessione basta): 1 file alla volta.'
        } else {
            $par = 3
            Write-Host 'Limite del provider per connessione: 3 file in parallelo.'
        }
    } else {
        Write-Host 'Test non riuscito, uso 2 in parallelo.'
    }
}
Write-Host "Download paralleli: $par"
Write-Host ''

$procs = @()
for ($i = 0; $i -lt $total; $i++) {
    $url = $urls[$i]
    # NB: -C (resume) non va con -J (nome dall'header): curl li rifiuta insieme.
    # Ogni download apre la sua finestra con la sua barra (senza -NoNewWindow).
    $p = Start-Process -FilePath 'curl.exe' `
        -ArgumentList @('-L', '-J', '-O', '--retry', '3', $url) `
        -PassThru
    $procs += $p
    Write-Host "Avviato file $($i + 1)/$total (finestre aperte: $($procs.Count))"
    if ($procs.Count -ge $par) {
        $procs | Wait-Process
        $procs = @()
    }
}
if ($procs.Count) { $procs | Wait-Process }
Write-Host "Fatto ($total file). Controlla i .rar in $destDir"
