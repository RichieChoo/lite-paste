"""Verify real resource workers with synthetic text and a public system-app icon."""
from pathlib import Path
import os
import subprocess

root = Path(__file__).resolve().parents[1]
products = Path(os.environ.get('R1_PROBE_PRODUCTS', root / '.build/r1-xcode/Build/Products/Debug'))
output = root / '.build/resource-worker-probe'
files = ['App/ClipboardResourceWorker.swift', 'App/ClipboardSourcePresentation.swift',
         'App/ClipboardCardPreview.swift', 'Verification/ResourceWorkerProbe.swift']
sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', 'arm64-apple-macos14.0',
                '-I', str(products), str(products / 'R1Core.o'),
                *[str(root / f) for f in files], '-o', str(output)], check=True, timeout=120)
subprocess.run([str(output)], check=True, timeout=60)
