# /// script
# requires-python = ">=3.10"
# dependencies = ["cairosvg>=2.7", "pillow>=10", "qrcode>=7"]
# ///
"""Rebuild the staged architecture SVG inside talk/lightning_talk.html.

    uv run talk/build_staged_svg.py BOARD.svg [--preview OUT_DIR]

BOARD.svg is a Whiteboard MCP `save_svg` export of the architecture canvas,
and talk/architecture_whiteboard.json its `save_json` export from the same
moment (the JSON gives element ids; the SVG has none). The slide-version
elements are grouped into five reveal stages by id and written as one inline
<svg> that the deck steps through with the arrow key.

Every stage carries a "built with Whiteboard MCP" watermark with a QR code
in the bottom-right corner. The flat exports talk/img/architecture.svg and
architecture.png (all stages) are rewritten too.

--preview also renders each cumulative stage to PNG in OUT_DIR.
"""
import json, re, sys
from pathlib import Path

HERE = Path(__file__).parent
board_svg = Path(sys.argv[1])
preview = Path(sys.argv[sys.argv.index('--preview') + 1]) if '--preview' in sys.argv else None
CROP = (1788, 1608, 3412, 2496)   # bottom margin holds the watermark

def ids(*specs):
    out = []
    for sp in specs:
        out += [f'el-{n}' for n in range(sp[0], sp[1] + 1)] if isinstance(sp, tuple) else [f'el-{sp}']
    return out

STAGES = {
    1: ids(127, 128, 135, 136, 131, 132, 220),                       # backend region + store line
    2: ids(260, (286, 300), 276, 301),                               # the flux loop
    3: ids(129, 130, 166, (167, 192), 193, 203, 204, 137, 138),      # widgets tree + the two arrows
    4: ids(141, 142, 248, 249, 163, 162, 259),                       # scenic band: viewport, push_graph, raw input
    5: ids(164, 256, 257, 258, 207, 208, (250, 255), 216, 217),      # over the wire + driver
}

els = json.load(open(HERE / 'architecture_whiteboard.json'))['elements']
els = sorted(els, key=lambda e: e.get('zIndex', 0))
svg = board_svg.read_text()
head = svg[:svg.index('>', svg.index('<svg')) + 1]
body = svg[len(head):svg.rindex('</svg>')]

nodes, depth, start = [], 0, None
for m in re.finditer(r'<(/?)([a-zA-Z]+)[^>]*?(/?)>', body):
    close, tag, selfc = m.group(1), m.group(2), m.group(3)
    if close:
        depth -= 1
        if depth == 0: nodes.append((tag, body[start:m.end()])); start = None
        continue
    if depth == 0: start = m.start()
    if selfc:
        if depth == 0: nodes.append((tag, body[start:m.end()])); start = None
    else:
        depth += 1
rest = nodes[1:]  # nodes[0] is the canvas background

k, mapping = 0, {}
for e in els:
    if e['type'] == 'arrow':
        assert rest[k][0] == 'defs' and f'arrowhead-{e["id"]}' in rest[k][1] and rest[k + 1][0] == 'path', e['id']
        parts = [rest[k][1], rest[k + 1][1]]; k += 2
        if e.get('label'):
            assert rest[k][0] == 'text', e['id']; parts.append(rest[k][1]); k += 1
        mapping[e['id']] = parts
    else:
        want = {'rectangle': 'rect', 'text': 'text', 'freehand': 'path', 'line': 'path'}[e['type']]
        assert rest[k][0] == want, (e['id'], e['type'], rest[k][0])
        mapping[e['id']] = [rest[k][1]]; k += 1
assert k == len(rest), 'svg/json element counts differ'

assigned = set(sum(STAGES.values(), []))
missing = [i for i in assigned if i not in mapping]
assert not missing, f'ids not on the board: {missing}'
x0, y0, x1, y1 = CROP
def inside(e):
    xs = [e.get('x', 0)] + [p['x'] for p in e.get('points', [])]
    ys = [e.get('y', 0)] + [p['y'] for p in e.get('points', [])]
    return all(x0 <= x <= x1 for x in xs) and all(y0 <= y <= y1 for y in ys)
stray = [e['id'] for e in els if inside(e) and e['id'] not in assigned]
if stray:
    print('WARNING: inside the crop but in no stage:', stray)

def watermark():
    import qrcode
    q = qrcode.QRCode(error_correction=qrcode.constants.ERROR_CORRECT_M, border=0)
    q.add_data('https://whiteboard-mcp.com/'); q.make(fit=True)
    m = q.get_matrix(); n = len(m); size = 64; cell = size / n
    qx, qy = x1 - 14 - size, y1 - 10 - size
    cells = ''.join(f'M{qx + c * cell:.2f} {qy + r * cell:.2f}h{cell:.2f}v{cell:.2f}h-{cell:.2f}z'
                    for r, row in enumerate(m) for c, v in enumerate(row) if v)
    tx = qx - 14
    return (f'<g data-watermark="1">'
            f'<path d="{cells}" fill="#3a3350"/>'
            f'<text x="{tx}" y="{qy + 26}" text-anchor="end" font-size="15" font-family="sans-serif" fill="#3a3350">built with Whiteboard MCP</text>'
            f'<text x="{tx}" y="{qy + 48}" text-anchor="end" font-size="13" font-family="mono" fill="#6f6787">whiteboard-mcp.com</text>'
            f'</g>')

out = [f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x0} {y0} {x1 - x0} {y1 - y0}" class="fill arch" role="img" aria-label="Quillex architecture, revealed in five steps">',
       f'<rect x="{x0}" y="{y0}" width="{x1 - x0}" height="{y1 - y0}" rx="14" fill="#ffffff"/>',
       watermark()]
for n in sorted(STAGES):
    out.append(f'<g data-build="{n}">')
    for i in STAGES[n]: out += mapping[i]
    out.append('</g>')
out.append('</svg>')
staged = '\n'.join(out)
(HERE / 'img' / 'architecture_staged.svg').write_text(staged)

html_path = HERE / 'lightning_talk.html'
html = html_path.read_text()
a = html.index('<svg xmlns="http://www.w3.org/2000/svg" viewBox="'); a = html.rindex('\n', 0, a) + 1
b = html.index('</svg>', a) + len('</svg>')
html = html[:a] + '      ' + staged + html[b:]
html_path.write_text(html)
print(f'staged svg: {len(staged)} bytes, {len(STAGES)} stages, written into {html_path.name}')

import cairosvg
def renderable(svg_text):
    return svg_text.replace('font-family="mono"', 'font-family="DejaVu Sans Mono, monospace"').replace('font-family="sans-serif"', 'font-family="DejaVu Sans, sans-serif"')
flat = renderable(staged).replace(' class="fill arch"', '')
(HERE / 'img' / 'architecture.svg').write_text(flat)
cairosvg.svg2png(bytestring=flat.encode(), write_to=str(HERE / 'img' / 'architecture.png'), scale=2, background_color='white')
print('flat exports: talk/img/architecture.svg, architecture.png')

if preview:
    preview.mkdir(parents=True, exist_ok=True)
    for n in sorted(STAGES):
        cut = re.sub(r'<g data-build="(\d+)">.*?</g>', lambda m: m.group(0) if int(m.group(1)) <= n else '', staged, flags=re.S)
        cairosvg.svg2png(bytestring=renderable(cut).encode(), write_to=str(preview / f'stage{n}.png'), scale=1, background_color='white')
    print('previews in', preview)
