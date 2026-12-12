"""Exercise scroll geometry invalidation offscreen using synthetic local fixtures."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile

root = Path(__file__).resolve().parents[1]
source = Path(sys.argv[1]) if len(sys.argv) > 1 else root / 'App/QuickPasteView.swift'
text = source.read_text()
wrapper = root / 'App/ClipboardScrollView.swift'
extracted = wrapper.exists() and 'ClipboardScrollView(' in text
isolated = extracted or 'ClipboardScrollState()' in text
text = text.replace('var body: some View {', 'var body: some View {\n        let _ = { ScrollProbeStats.bodies += 1 }()', 1)
marker = '        history.results(query:' if '        history.results(query:' in text else '        history.filtered(query:'
assert marker in text
text = text.replace(marker, '        ScrollProbeStats.filters += 1\n        return ' + marker.strip(), 1)
if not extracted:
    assignment = ('scrollMetrics.value = ClipboardScrollState.Metrics' if isolated else 'scrollMetrics = ScrollMetrics')
    callback = '\n            ScrollProbeStats.pushOffset = { value in ' + assignment + '(contentWidth: 10000, viewportWidth: 1440, offset: value) }'
    assert '.onAppear {' in text
    text = text.replace('.onAppear {', '.onAppear {' + callback, 1)
products = Path(os.environ.get('R1_PROBE_PRODUCTS', root / '.build/r1-xcode/Build/Products/Debug'))
with tempfile.TemporaryDirectory(prefix='scroll-probe-', dir=root / '.build') as temporary:
    work = Path(temporary)
    derived = work / 'QuickPasteView.swift'
    derived.write_text(text)
    files = [derived, root / 'Verification/ScrollInvalidationProbe.swift']
    files += [path for path in sorted((root / 'App').glob('*.swift'))
              if path.name not in ('R1App.swift', 'QuickPasteView.swift', 'ClipboardScrollView.swift')]
    if extracted:
        wrapper_text = wrapper.read_text()
        marker = '} action: { _, value in metrics.value = value }'
        assert marker in wrapper_text
        callback = '\n            .onAppear { ScrollProbeStats.pushOffset = { value in metrics.value = .init(contentWidth: 10000, viewportWidth: 1440, offset: value) } }'
        wrapper_copy = work / wrapper.name
        wrapper_copy.write_text(wrapper_text.replace(marker, marker + callback, 1))
        files.append(wrapper_copy)
    elif wrapper.exists():
        files.append(wrapper)
    executable = work / 'probe'
    target = 'arm64-apple-macos14.0' if extracted else 'arm64-apple-macos15.0'
    sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', target,
                    '-I', str(products), str(products / 'R1Core.o'), *map(str, files), '-o', str(executable)], check=True)
    subprocess.run([str(executable), *(['--expect-isolated'] if isolated else [])], check=True)
