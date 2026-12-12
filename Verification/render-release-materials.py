"""Render current native views with synthetic data, without user UI or keychain access."""
from pathlib import Path
import argparse,subprocess
p=argparse.ArgumentParser();p.add_argument('--products',type=Path,required=True);p.add_argument('--output',type=Path,required=True);a=p.parse_args()
root=Path(__file__).resolve().parents[1];a.output.mkdir(parents=True,exist_ok=True)
work=a.output/'renderer';work.mkdir(exist_ok=True)
text=(root/'App/QuickPasteView.swift').read_text();marker='         .onChange(of: presentationID, initial: true)';assert marker in text
callback='''
        .onAppear {
            ReleaseMaterialActions.apply = { mode in
                query = ""
                selectType(mode == "text" ? .text : .all)
                favoritesOnly = mode == "favorites"
                if let first = items.first { chooseSingle(first) }
                searchFocused = true
            }
            ReleaseMaterialActions.count = { items.count }
        }
'''
copy=work/'QuickPasteView.swift';copy.write_text(text.replace(marker,callback+marker,1))
files=[copy,root/'Verification/RenderReleaseMaterials.swift']+[x for x in sorted((root/'App').glob('*.swift')) if x.name not in ['R1App.swift','QuickPasteView.swift']]
sdk=subprocess.check_output(['xcrun','--sdk','macosx','--show-sdk-path'],text=True).strip();executable=work/'render'
subprocess.run(['xcrun','swiftc','-parse-as-library','-sdk',sdk,'-target','arm64-apple-macos14.0','-D','R1_APP_STORE','-I',str(a.products),str(a.products/'R1Core.o'),*map(str,files),'-o',str(executable)],check=True,timeout=180)
subprocess.run([str(executable),str(a.output.resolve())],cwd=root.parent,check=True,timeout=90)
