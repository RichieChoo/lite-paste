"""Probe the real panel's first-card coordinate with synthetic history and a named pasteboard."""
import os
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
legacy = '--legacy' in sys.argv
work = Path(os.environ.get('R1_SPACING_WORK', root / '.build/scroll-spacing-probe' / ('legacy' if legacy else 'modern')))
products = Path(os.environ.get('R1_PROBE_PRODUCTS', root / '.build/r1-xcode/Build/Products/Debug'))
work.mkdir(parents=True, exist_ok=True)
quick = (root / 'App/QuickPasteView.swift').read_text()
marker = '         .onChange(of: presentationID, initial: true)'
assert quick.count(marker) == 1
quick = quick.replace(marker, '''
        .onAppear {
            ScrollSpacingProbeActions.choose = { i in if items.indices.contains(i) { chooseSingle(items[i]) } }
            ScrollSpacingProbeActions.selectType = { selectType($0) }
            ScrollSpacingProbeActions.snapshot = { (items.map(\\.id), selection) }
        }
''' + marker, 1)
marker = '.accessibilityIdentifier("quick.card-\\(entry.id.uuidString)")'
assert quick.count(marker) == 1
quick = quick.replace(marker, marker + '.background { ScrollSpacingMarker(id: entry.id) }')
(work/'QuickPasteView.swift').write_text(quick)
wrapper = (root/'App/ClipboardScrollView.swift').read_text()
if legacy:
    marker = 'if #available(macOS 15.0, *) {'
    assert wrapper.count(marker) == 1
    wrapper = wrapper.replace(marker, 'if #available(macOS 15.0, *), ProcessInfo.processInfo.environment["R1_FORCE_LEGACY"] != "1" {')
    os.environ['R1_FORCE_LEGACY'] = '1'
(work/'ClipboardScrollView.swift').write_text(wrapper)
files = [root/'Verification/ScrollSpacingProbe.swift', work/'QuickPasteView.swift', work/'ClipboardScrollView.swift']
files += sorted(p for p in (root/'App').glob('*.swift') if p.name not in ('QuickPasteView.swift','ClipboardScrollView.swift','R1App.swift'))
sdk = subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'], text=True).strip()
executable = work/'probe'
subprocess.run(['xcrun','swiftc','-parse-as-library','-sdk',sdk,'-target','arm64-apple-macos14.0',
                '-I',str(products),str(products/'R1Core.o'),*map(str,files),'-o',str(executable)], check=True, timeout=120)
subprocess.run([str(executable)], check=True, timeout=90)
