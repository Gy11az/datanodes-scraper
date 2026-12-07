# Datanodes Link Extractor

Converts datanodes.to share links into direct download URLs (paste them into IDM / JDownloader).

## Requirements

- Python 3.9+
- Google Chrome installed (Windows, macOS o Linux) — lo script gira **in modalità visibile** perché il Cloudflare Turnstile rileva i browser headless
- `patchright` + `rich` (in `requirements.txt`), nessun browser scaricato: usa il tuo Chrome

## Usage

1. Metti i link in `links.txt` (uno per riga).
2. Esegui:
   - macOS/Linux: `./run.sh`
   - Windows: `run.bat`
3. A fine run `output.txt` contiene gli URL diretti (un file scaricabile = 200/206, con `accept-ranges` per IDM).

## Come funziona (2026)

Il sito non usa più "File Ready / Start Download". Il flusso attuale è:

`link -> Continue (#method_free) -> Turnstile (auto o click sulla checkbox "non sono un robot") -> Free download -> redirect al dlproxy diretto`

I worker usano profili Chrome separati, bloccano le finestre pubblicitarie (`window.open` zittito) e registrano il redirect verso il dlproxy come URL diretto. `NUM_WORKERS = 4` in `scraper.py`: abbassa a 2–3 se il PC soffre 4 finestre Chrome.

## Note

- Se Turnstile chiede il click, lo script lo fa da solo (vedi log `TICK:`).
- Gli URL diretti sono firmati e scadono: estraili poco prima di scaricare.
- Retry automatico di quelli falliti in seconda passata.
