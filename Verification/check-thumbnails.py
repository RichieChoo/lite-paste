"""Check thumbnail responsiveness without reading the system clipboard."""
from pathlib import Path
import os
import subprocess

root = Path(__file__).resolve().parents[1]
products = Path(os.environ.get('R1_PROBE_PRODUCTS', root / '.build/r1-xcode/Build/Products/Debug'))
output = root / '.build/thumbnail-decoding-probe'
sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', 'arm64-apple-macos14.0',
                '-I', str(products), str(products / 'R1Core.o'),
                str(root / 'App/ClipboardMediaPreview.swift'),
                str(root / 'App/ClipboardResourceWorker.swift'),
                str(root / 'Verification/ThumbnailDecodingProbe.swift'), '-o', str(output)], check=True)
subprocess.run([str(output)], check=True)
