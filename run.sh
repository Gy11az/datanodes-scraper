#!/bin/bash
# DataNodes extractor (macOS/Linux)
cd "$(dirname "$0")"
if [ ! -d .venv ]; then
    python3 -m venv .venv
    ./.venv/bin/pip install -q -r requirements.txt
    ./.venv/bin/patchright install chrome
fi
exec ./.venv/bin/python scraper.py
