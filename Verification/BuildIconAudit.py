"""Build the local icon review table; no browser access, app launch or network."""
import base64
import csv
import html
import json
import sys
from pathlib import Path

folder = Path(sys.argv[1])
rows = json.loads((folder / "colors.json").read_text())
previous = {r["application"]["path"]: r for r in json.loads((folder / "colors-build18.json").read_text())}


def rgb(values):
    return tuple(int(v * 255 + .5) for v in values)


def hex_color(values):
    return "#" + "".join(f"{v:02X}" for v in rgb(values))


def swatch(values):
    if not values:
        return "未获取"
    color = hex_color(values)
    return f'<div class="swatch" style="background:{color}"></div><code>{color}</code><small class="extra">RGB {", ".join(map(str, rgb(values)))}</small>'


table = []
with (folder / "colors.csv").open("w", newline="", encoding="utf-8-sig") as file:
    writer = csv.writer(file)
    writer.writerow(["应用", "Bundle ID", "旧算法HEX", "新主体颜色HEX", "新主体RGB", "浅色卡头HEX", "浅色卡头RGB", "主体色覆盖率", "取图方式", "安装路径"])
    for index, row in enumerate(rows, 1):
        app = row["application"]
        old = previous.get(app["path"], {})
        raw, tint = row.get("rawRGB"), row.get("headerRGB")
        old_rgb = old.get("rawRGB")
        name = html.escape(app["name"])
        bundle = app.get("bundleIdentifier") or ""
        key = html.escape((bundle or app["path"]) + "|" + app["path"], quote=True)
        search = html.escape((app["name"] + " " + bundle).lower(), quote=True)
        image = ""
        if row.get("iconFile"):
            encoded = base64.b64encode((folder / row["iconFile"]).read_bytes()).decode()
            image = f'<img alt="" width="40" height="40" src="data:image/png;base64,{encoded}">'
        note = "r1 图标路径" if row["lookupMethod"] == "r1" else "安装目录图标；r1 当前未解析"
        preview = "未获取"
        if tint:
            preview = f'<div class="card"><div class="cap" style="background:{hex_color(tint)}">{name}</div><div class="paper">白色正文</div></div><code>{hex_color(tint)}</code>'
        table.append(f'<tr data-search="{search}"><td class="num">{index}</td><td><div class="app">{image}<div><b>{name}</b><small>{html.escape(bundle)}</small><details class="extra"><summary>安装路径 / 取图方式</summary>{html.escape(app["path"])}<br>{note}<br>主体色覆盖率 {row.get("dominance", 0):.1%}</details></div></div></td><td>{swatch(old_rgb)}</td><td>{swatch(raw)}</td><td>{preview}</td><td><label><input type="checkbox" data-key="{key}"> 待调整</label></td></tr>')
        writer.writerow([app["name"], bundle, hex_color(old_rgb) if old_rgb else "", hex_color(raw) if raw else "", rgb(raw) if raw else "", hex_color(tint) if tint else "", rgb(tint) if tint else "", row.get("dominance"), note, app["path"]])

page = '''<!doctype html><html lang="zh-CN"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>r1 · 主体取色对照 · build 19</title>
<style>*{box-sizing:border-box}body{margin:0;background:#f8f9fb;color:#242831;font:13px -apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif}main{max-width:1300px;margin:auto;padding:22px 18px}h1{font-size:24px;margin:0 0 10px;letter-spacing:-.4px}p{color:#66707e;line-height:1.7;margin:7px 0;max-width:1100px}.controls{position:sticky;top:0;z-index:3;display:flex;align-items:center;flex-wrap:wrap;gap:14px;padding:14px 0;background:#f8f9fb}#search{width:310px;max-width:50vw;border:1px solid #d8dde5;border-radius:10px;padding:10px 12px;background:#fff;font:inherit}#count{margin-left:auto;color:#66707e;font-size:12px}.scroll{overflow-x:auto}table{width:100%;min-width:750px;border-collapse:separate;border-spacing:0;border:1px solid #e0e4ea;border-radius:12px;overflow:hidden;background:#fff}th{text-align:left;background:#eef1f5;font-size:12px;font-weight:600;color:#596473;padding:12px}td{border-top:1px solid #edf0f4;padding:14px 12px;vertical-align:middle}td.num{width:36px;font-size:11px;color:#9199a4}.app{display:flex;align-items:center;gap:10px;min-width:190px}.app img{object-fit:contain;flex-shrink:0}.app b{font-size:13px}small{display:block;font-size:10px;color:#7e8794;line-height:1.5;margin-top:4px;overflow-wrap:anywhere;max-width:210px}code{display:block;font:11px ui-monospace,SFMono-Regular,monospace;margin-top:5px}.swatch{width:90px;height:28px;border:1px solid #00000012;border-radius:6px}.card{width:155px;border:1px solid #dde2e9;border-radius:8px;overflow:hidden}.cap{height:25px;padding:6px 8px;font-size:10px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}.paper{background:#fff;color:#75808d;font-size:10px;padding:8px}details{font-size:10px;color:#9098a4;max-width:220px;overflow-wrap:anywhere}summary{cursor:pointer;margin-top:5px}label{font-size:12px;white-space:nowrap;cursor:pointer}input[type=checkbox]{accent-color:#4585dd;vertical-align:middle}tr.flagged td{background:#fffdf5}tr[hidden]{display:none}.compact td{padding:8px 12px}.compact .extra{display:none}.compact .app img{width:34px;height:34px}.compact .swatch{height:20px}.compact .paper{padding:5px 8px}footer{color:#9299a4;font-size:11px;margin-top:15px}</style>
<main><h1>图标主体取色 · 调整前后对照</h1><p>2026-10-14 · build 19 · 125 个应用。新版降低灰色底板、黑白区域和深色背景的权重，优先主体彩色像素；中心区域优先，相近色调合并，最终仍取真实 RGB。纯黑白图标保留中性色，不强行加色。</p><p>浅色卡头仍为 86% 白色 + 14% 主体颜色，正文始终为白色。原来的“待调整”标记保留在本浏览器；这张表同时展示旧算法，方便逐个核对。</p><div class="controls"><input id="search" type="search" placeholder="搜索应用名或 Bundle ID"><label><input id="only" type="checkbox"> 只看待调整</label><label><input id="compact" type="checkbox" checked> 紧凑列表</label><span id="count"></span></div><div class="scroll"><table class="compact"><thead><tr><th>#</th><th>应用 / 图标</th><th>旧算法</th><th>新主体取色</th><th>浅色卡头 / 白色正文</th><th>核对</th></tr></thead><tbody>''' + "".join(table) + '''</tbody></table></div><footer>扫描 /Applications、~/Applications、/System/Applications，排除内嵌 Helper 和系统设置。News / Tailscale 的安装目录取图已标注。仅本地静态文件，不联网、不读取剪贴板、不启动来源应用。主体识别是视觉启发式，不能保证等同品牌标准色。</footer></main>
<script>const rows=[...document.querySelectorAll('tbody tr')],search=document.querySelector('#search'),only=document.querySelector('#only'),compact=document.querySelector('#compact'),count=document.querySelector('#count');let flags={};try{flags=JSON.parse(localStorage.getItem('r1-icon-audit-flags')||'{}')}catch{}function update(){let visible=0,marked=0;let q=search.value.trim().toLowerCase();for(const row of rows){let cb=row.querySelector('[data-key]');row.classList.toggle('flagged',cb.checked);if(cb.checked)marked++;row.hidden=!row.dataset.search.includes(q)||(only.checked&&!cb.checked);if(!row.hidden)visible++}count.textContent=`显示 ${visible} / ${rows.length} · 待调整 ${marked}`;document.querySelector('table').classList.toggle('compact',compact.checked)}for(const row of rows){const cb=row.querySelector('[data-key]');cb.checked=!!flags[cb.dataset.key];cb.addEventListener('change',()=>{flags[cb.dataset.key]=cb.checked;try{localStorage.setItem('r1-icon-audit-flags',JSON.stringify(flags))}catch{}update()})}only.checked=rows.some(row=>row.querySelector('[data-key]').checked);search.addEventListener('input',update);only.addEventListener('change',update);compact.addEventListener('change',update);update();</script></html>'''
(folder / "index.html").write_text(page)
print(f"Built {len(rows)} comparison rows; existing browser review keys preserved.")
