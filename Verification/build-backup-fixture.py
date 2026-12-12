"""Build an independently identified, sandboxed fixture for native backup-panel checks."""
from pathlib import Path
import plistlib
import subprocess

root = Path(__file__).resolve().parents[1]
products = root / '.build/r1-xcode/Build/Products/Debug'
app = root / '.build/HistoryTransferFixture.app'
contents = app / 'Contents'
(contents / 'MacOS').mkdir(parents=True, exist_ok=True)
with (contents / 'Info.plist').open('wb') as f:
    plistlib.dump({'CFBundleIdentifier': 'com.sleepworks.r1.backup-fixture',
                  'CFBundleName': 'r1 Backup Fixture', 'CFBundleExecutable': 'BackupFixture',
                  'CFBundlePackageType': 'APPL', 'LSMinimumSystemVersion': '14.0'}, f)
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-target', 'arm64-apple-macos14.0',
                '-I', str(products), str(products / 'R1Core.o'),
                str(root / 'App/HistoryTransferSection.swift'),
                str(root / 'App/AppSettingsView.swift'),
                str(root / 'App/SystemLoginItemService.swift'),
                str(root / 'Verification/HistoryTransferFixture.swift'),
                '-o', str(contents / 'MacOS/BackupFixture')], check=True, timeout=120)
subprocess.run(['codesign', '--force', '--sign', '-', '--entitlements',
                str(root / 'Store/Store.entitlements'), str(app)], check=True, timeout=30)
print(app)
