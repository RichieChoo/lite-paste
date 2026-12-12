"""Build and run the actual panel controller against synthetic history only."""
from pathlib import Path
import os
import subprocess
import sys
import plistlib
import shutil

root = Path(__file__).resolve().parents[1]
products = Path(os.environ.get('R1_PROBE_PRODUCTS', root / '.build/r1-xcode/Build/Products/Debug'))
output = root / '.build/panel-presentation-probe'
files = [root / 'Verification/PanelPresentationProbe.swift']
files += [path for path in sorted((root / 'App').glob('*.swift')) if path.name != 'R1App.swift']
sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', 'arm64-apple-macos14.0',
                '-I', str(products), str(products / 'R1Core.o'), *map(str, files), '-o', str(output)], check=True, timeout=120)
app = root / '.build/PanelPresentationProbe.app'
binary = app / 'Contents/MacOS/probe'
binary.parent.mkdir(parents=True, exist_ok=True)
shutil.copy2(output, binary)
(app / 'Contents/Info.plist').write_bytes(plistlib.dumps({
    'CFBundleIdentifier': 'com.sleepworks.r1.presentation-probe',
    'CFBundleExecutable': 'probe', 'CFBundleName': 'r1 Performance Fixture',
    'CFBundlePackageType': 'APPL', 'LSUIElement': True,
}))
arguments = sys.argv[1:] or ["2000", "--verify"]
subprocess.run([str(output), *arguments], check=True, timeout=120)
