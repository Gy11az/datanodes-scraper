@echo off
rem DataNodes extractor (Windows)
cd /d "%~dp0"
if not exist .venv (
    python -m venv .venv
    .venv\Scripts\pip install -q -r requirements.txt
    .venv\Scripts\patchright install chrome
)
.venv\Scripts\python scraper.py
pause
