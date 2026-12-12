"""Exercise the app's own settings UI with disposable synthetic history."""
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
products = root / '.build/r1-xcode/Build/Products/Debug'
output = root / '.build/retention-settings-probe'
files = [root / 'App/AppSettingsView.swift', root / 'App/AppBrand.swift', root / 'App/HistoryTransferSection.swift', root / 'App/SystemLoginItemService.swift', root / 'Verification/RetentionSettingsProbe.swift']
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-target', 'arm64-apple-macos14.0',
                '-I', str(products), str(products / 'R1Core.o'), *map(str, files), '-o', str(output)], check=True, timeout=120)
subprocess.run([str(output), str(root / '.build/settings-preview')], check=True, timeout=60)
