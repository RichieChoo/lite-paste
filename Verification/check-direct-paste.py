"""Exercise production copy/hide with synthetic history and a fake event destination."""
from pathlib import Path
import argparse, subprocess, tempfile

p=argparse.ArgumentParser()
p.add_argument('--products',type=Path,required=True)
p.add_argument('--fixture',type=Path,required=True)
a=p.parse_args()
root=Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix='paste-panel-',dir=root/'.build') as tmp:
    work=Path(tmp)
    text=(root/'App/QuickPanelController.swift').read_text()
    assert text.count('private let pasteAccess = AppKitDirectPasteAccess()')==1
    text=text.replace('private let pasteAccess = AppKitDirectPasteAccess()', 'private let pasteAccess = FixturePasteAccess()')
    text=text.replace('private func paste(_ entry:', 'func paste(_ entry:')
    controller=work/'QuickPanelController.swift';controller.write_text(text)
    files=[root/'Verification/DirectPastePanelProbe.swift',controller]
    files += [f for f in sorted((root/'App').glob('*.swift')) if f.name not in ['R1App.swift','QuickPanelController.swift']]
    sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip()
    exe=work/'probe'
    subprocess.run(['xcrun','swiftc','-parse-as-library','-sdk',sdk,'-I',str(a.products),str(a.products/'R1Core.o'),*map(str,files),'-o',str(exe)],check=True,timeout=180)
    subprocess.run([str(exe),str(a.fixture.resolve())],check=True,timeout=90)
