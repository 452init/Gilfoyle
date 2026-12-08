#!/usr/bin/env python3
# ingest_raw.py

import os

print("🧠 Starting offline ingestion...")

for root, _, files in os.walk("data/raw"):
    for file in files:
        if file.startswith('.') or file.endswith('.tmp') or file.endswith('.log'):
            continue
        path = os.path.join(root, file)
        if os.path.getsize(path) < 10:
            continue
        print(f"📥 Ingesting: {path}")
        os.system(f'echo ":ingest {path}" | ./llmctl')

print("🔥 Ingestion complete. Your AI is now weaponized.")
