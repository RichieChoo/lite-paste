#!/usr/bin/env python3
"""Build public pages only; application artifacts and redemption secrets stay private."""
import shutil
from pathlib import Path
HERE=Path(__file__).resolve().parent
public=HERE/'public';dist=HERE/'dist'
if dist.exists():shutil.rmtree(dist)
dist.mkdir()
allowed={'.html','.css','.js','.png','.webp','.svg','.ico','.txt','.json'}
for path in public.rglob('*'):
 if path.is_file():
  relative=path.relative_to(public)
  assert not path.is_symlink() and path.suffix in allowed,path
  assert relative.parts[0]!='downloads' and relative.name!='release.json',path
  if path.suffix in {'.html','.js','.json'}:
   content=path.read_text()
   assert '测试版' not in content,path
  target=dist/relative;target.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(path,target)
print(f'Built {dist}: public pages and assets only; DMG bytes and secrets remain outside dist.')
