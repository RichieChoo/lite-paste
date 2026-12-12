"""Compile and exercise the actual settings view with injected authorization."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
products = root / '.build/xcode/Build/Products/Debug'
with tempfile.TemporaryDirectory(prefix='settings-permission-', dir=root / '.build') as temporary:
    work = Path(temporary)
    source = (root / 'App/AppSettingsView.swift').read_text()
    marker = '.onAppear { guide = PastePermissionGuideState(authorization: permission.authorization) }'
    assert marker in source
    source = source.replace(marker, '''.onAppear {
            guide = PastePermissionGuideState(authorization: permission.authorization)
            SettingsPermissionProbeActions.toggle = { guide.toggle() }
            SettingsPermissionProbeActions.expanded = { guide.isExpanded }
            SettingsPermissionProbeActions.title = { permissionTitle }
        }''', 1)
    derived = work / 'AppSettingsView.swift'
    derived.write_text(source)
    files = [derived, root / 'App/HistoryTransferSection.swift', root / 'App/SystemLoginItemService.swift',
             root / 'Verification/SettingsPermissionProbe.swift']
    sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
    executable = work / 'probe'
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', 'arm64-apple-macos14.0',
                    '-I', str(products), str(products / 'R1Core.o'), *map(str, files), '-o', str(executable)],
                   check=True, timeout=120)
    subprocess.run([str(executable), str(root / '.build/settings-permission-preview')], check=True, timeout=60)
