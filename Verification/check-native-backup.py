"""Verify real backup operations and native accessory sizing with synthetic local files."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
products = root / '.build/r1-xcode/Build/Products/Debug'
output = root / '.build/native-backup-operation-probe'
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-target', 'arm64-apple-macos14.0',
                '-I', str(products), str(products / 'R1Core.o'),
                str(root / 'App/HistoryTransferSection.swift'),
                str(root / 'Verification/HistoryTransferOperationProbe.swift'),
                '-o', str(output)], check=True, timeout=120)
subprocess.run([str(output)], check=True, timeout=45)
