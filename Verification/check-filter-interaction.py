"""Measure real filter/favorite handlers with synthetic data and local rendering."""
from pathlib import Path
import os
import subprocess
import tempfile
import sys

root = Path(__file__).resolve().parents[1]
products = Path(os.environ.get('R1_PROBE_PRODUCTS', root / '.build/r1-xcode/Build/Products/Debug'))
text = (root / 'App/QuickPasteView.swift').read_text()
favorite = 'toggleFavorites(selectedIDs)'
callbacks = r'''
        .onAppear {
            FilterProbeActions.query = { query = $0 }
            FilterProbeActions.focusState = { searchFocused }
            FilterProbeActions.focus = { searchFocused = $0 }
            FilterProbeActions.type = { cycleType(1) }
            FilterProbeActions.application = { cycleApplication() }
            FilterProbeActions.favorites = { favoritesOnly.toggle() }
            FilterProbeActions.favorite = {
                if let first = items.first { chooseSingle(first) }
                FAVORITE_ACTION
            }
            FilterProbeActions.reset = { selectType(.all); clearApplication(); favoritesOnly = false }
            FilterProbeActions.selectFirst = { if let first = items.first { chooseSingle(first) } }
            FilterProbeActions.selectionState = { (selectedIDs, selectionAnchor, panelError) }
            FilterProbeActions.deleteTargets = { deleteCards($0) }
            FilterProbeActions.click = { choose(items[$0]) }
            FilterProbeActions.snapshot = { (typeFilter, applicationFilter, favoritesOnly, items.map(\.id), selection) }
        }
'''.replace('FAVORITE_ACTION', favorite)
marker = '         .onChange(of: presentationID, initial: true)'
assert marker in text
with tempfile.TemporaryDirectory(prefix='filter-probe-', dir=root / '.build') as temporary:
    work = Path(temporary)
    derived = work / 'QuickPasteView.swift'
    instrumented = text.replace(marker, callbacks + marker, 1)
    strip_start = instrumented.index('private struct ClipboardResultStrip')
    instrumented = instrumented[:strip_start] + instrumented[strip_start:].replace(
        '    var body: some View {', '    var body: some View {\n        let _ = { FilterProbeActions.stripBodies += 1 }()', 1)
    derived.write_text(instrumented)
    files = [derived, root / 'Verification/FilterInteractionProbe.swift']
    files += [p for p in sorted((root / 'App').glob('*.swift')) if p.name not in ('R1App.swift', 'QuickPasteView.swift', 'PanelKeyboardBridge.swift', 'ClipboardCardFace.swift')]
    bridge = (root / 'App/PanelKeyboardBridge.swift').read_text()
    marker = '        context.coordinator.handle = handle'
    callback = '''
        FilterProbeActions.key = { [weak coordinator = context.coordinator] event, window in
            guard let coordinator, coordinator.view?.window === window else { return false }
            return coordinator.handle?(event, window) == true
        }
'''
    assert marker in bridge
    bridge_copy = work / 'PanelKeyboardBridge.swift'
    bridge_copy.write_text(bridge.replace(marker, marker + callback, 1))
    files.append(bridge_copy)
    face = (root / 'App/ClipboardCardFace.swift').read_text()
    face_copy = work / 'ClipboardCardFace.swift'
    face_copy.write_text(face.replace('    var body: some View {',
        '    var body: some View {\n        FilterProbeActions.faceBodies += 1', 1))
    files.append(face_copy)
    executable = work / 'probe'
    sdk = subprocess.check_output(['xcrun', '--sdk', 'macosx', '--show-sdk-path'], text=True).strip()
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-sdk', sdk, '-target', 'arm64-apple-macos14.0',
                    '-I', str(products), str(products / 'R1Core.o'), *map(str, files), '-o', str(executable)], check=True, timeout=120)
    subprocess.run([str(executable), *sys.argv[1:]], check=True, timeout=180)
