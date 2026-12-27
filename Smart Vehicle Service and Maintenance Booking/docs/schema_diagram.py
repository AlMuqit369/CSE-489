"""Draws the ER diagram of the DBML schema as one large SVG page (HTML), for printing to PDF.

Usage: python -I schema_diagram.py smart_vehicle_service_schema.dbml schema.html
then open schema.html in Edge or Chrome and print it to PDF (one page, no margins).
"""
import html
import re
import sys

src, out = sys.argv[1], sys.argv[2]
text = open(src, encoding='utf8').read()

# ---------------------------------------------------------------- parse DBML
tables = {}
for m in re.finditer(r'^Table (\w+) \{(.*?)^\}', text, re.S | re.M):
    cols = []
    in_indexes = False
    in_note = False
    for line in m.group(2).split('\n'):
        s = line.strip()
        if in_note:
            if "'''" in s:
                in_note = False
            continue
        if s.count("'''") % 2 == 1:
            in_note = True
            continue
        if s.startswith('indexes'):
            in_indexes = True
            continue
        if in_indexes:
            if s == '}':
                in_indexes = False
            continue
        if not s or s.startswith(('//', 'Note', "'''")):
            continue
        mm = re.match(r'(\w+)\s+(\w+(?:\([^)]*\))?)\s*(\[(.*)\])?$', s)
        if not mm:
            continue
        settings = mm.group(4) or ''
        cols.append({
            'name': mm.group(1),
            'type': 'enum' if mm.group(2).lower().startswith('enum(') else mm.group(2).replace(' ', ''),
            'pk': re.search(r'\bpk\b', settings) is not None,
            'unique': re.search(r'\bunique\b', settings) is not None,
            'notnull': 'not null' in settings,
        })
    tables[m.group(1)] = cols

refs = []
for m in re.finditer(r'^Ref[^:]*:\s*(\w+)\.(\w+)\s*([<>-])\s*(\w+)\.(\w+)', text, re.M):
    a, ac, op, b, bc = m.groups()
    if op == '<':  # b.bc many -> a.ac one
        a, ac, b, bc = b, bc, a, ac
    refs.append({'from': a, 'fcol': ac, 'to': b, 'tcol': bc, 'one_to_one': op == '-'})

fk_cols = {(r['from'], r['fcol']): r['to'] for r in refs}

# ---------------------------------------------------------------- layout
# Columns of the page; each holds groups (title, colour, tables) stacked top to bottom.
LAYOUT = [
    [('Accounts & vehicles', '#2563eb', ['users', 'email_codes', 'vehicles', 'audit_logs']),
     ('Vehicle care', '#0891b2', ['service_history', 'maintenance_reminders'])],
    [('Garages, branches & services', '#059669', ['garages', 'garage_services', 'services', 'service_requests',
                                                   'garage_mechanics'])],
    [('Booking & repair workflow', '#d97706', ['bookings', 'booking_status_history', 'inspections',
                                               'inspection_findings', 'mechanic_assignments', 'repair_updates'])],
    [('Quotations', '#d97706', ['quotations', 'quotation_items']),
     ('Billing & reviews', '#dc2626', ['invoices', 'invoice_items', 'payments', 'reviews'])],
    [('Inventory & shop', '#7c3aed', ['inventory_parts', 'product_photos', 'inventory_transactions']),
     ('Chat', '#db2777', ['conversations', 'chat_messages'])],
    [('Shop orders', '#4f46e5', ['orders', 'order_items', 'order_status_history']),
     ('Roadside help', '#b45309', ['roadside_requests', 'roadside_declines', 'roadside_history'])],
]
placed = [t for col in LAYOUT for g in col for t in g[2]]
assert sorted(placed) == sorted(tables), (set(tables) - set(placed), set(placed) - set(tables))

BOX_W, HEAD_H, ROW_H = 300, 28, 17
COL_GAP, TABLE_GAP, GROUP_GAP, GROUP_PAD, GROUP_HEAD = 150, 22, 44, 14, 26
MARGIN_X, TOP = 110, 150

pos = {}      # table -> (x, y, h)
colour = {}
groups = []   # (title, colour, x, y, w, h)
max_y = 0
for ci, col in enumerate(LAYOUT):
    x = MARGIN_X + ci * (BOX_W + COL_GAP)
    y = TOP
    for title, c, names in col:
        gy = y
        y += GROUP_HEAD + GROUP_PAD
        for n in names:
            h = HEAD_H + ROW_H * len(tables[n]) + 6
            pos[n] = (x, y, h)
            colour[n] = c
            y += h + TABLE_GAP
        y += GROUP_PAD - TABLE_GAP
        groups.append((title, c, x - GROUP_PAD, gy, BOX_W + 2 * GROUP_PAD, y - gy))
        y += GROUP_GAP
    max_y = max(max_y, y)

WIDTH = MARGIN_X * 2 + len(LAYOUT) * BOX_W + (len(LAYOUT) - 1) * COL_GAP
HEIGHT = max_y + 40


def row_y(table, col):
    x, y, h = pos[table]
    names = [c['name'] for c in tables[table]]
    i = names.index(col)
    return y + HEAD_H + ROW_H * i + ROW_H / 2 + 3


# ---------------------------------------------------------------- edges
def end_marker(x, y, direction, many, c):
    """Crow's foot (many) or bar (one) at (x, y); direction +1 = line leaves to the right."""
    d = direction
    parts = []
    if many:
        parts.append(f'M{x + d * 14},{y} L{x},{y - 6} M{x + d * 14},{y} L{x},{y + 6} M{x + d * 14},{y} L{x},{y}')
        parts.append(f'M{x + d * 18},{y - 6} L{x + d * 18},{y + 6}')
    else:
        parts.append(f'M{x + d * 8},{y - 6} L{x + d * 8},{y + 6} M{x + d * 13},{y - 6} L{x + d * 13},{y + 6}')
    return f'<path d="{" ".join(parts)}" stroke="{c}" stroke-width="1.4" fill="none"/>'


edges_users, edges_other = [], []
for r in refs:
    fx, fy, _ = pos[r['from']]
    tx, ty, _ = pos[r['to']]
    y1 = row_y(r['from'], r['fcol'])
    y2 = row_y(r['to'], r['tcol'])
    to_users = r['to'] == 'users'
    c = '#94a3b8' if to_users else colour[r['from']]
    width = 1.1 if to_users else 1.6
    opacity = 0.55 if to_users else 0.9
    if fx == tx:  # same column: loop out on the left
        x1 = x2 = fx
        bend = 46 + abs(y2 - y1) * 0.08
        d = f'M{x1},{y1} C{x1 - bend},{y1} {x2 - bend},{y2} {x2},{y2}'
        m1 = end_marker(x1, y1, -1, not r['one_to_one'], c)
        m2 = end_marker(x2, y2, -1, False, c)
    else:
        if tx > fx:
            x1, x2, d1, d2 = fx + BOX_W, tx, 1, -1
        else:
            x1, x2, d1, d2 = fx, tx + BOX_W, -1, 1
        k = max(60, abs(x2 - x1) * 0.35)
        d = f'M{x1},{y1} C{x1 + d1 * k},{y1} {x2 + d2 * k},{y2} {x2},{y2}'
        m1 = end_marker(x1, y1, d1, not r['one_to_one'], c)
        m2 = end_marker(x2, y2, d2, False, c)
    path = f'<path d="{d}" stroke="{c}" stroke-width="{width}" fill="none" opacity="{opacity}"/>{m1}{m2}'
    (edges_users if to_users else edges_other).append(path)

# ---------------------------------------------------------------- boxes
def esc(s):
    return html.escape(str(s))


boxes = []
for n, (x, y, h) in pos.items():
    c = colour[n]
    boxes.append(f'<g><rect x="{x}" y="{y}" width="{BOX_W}" height="{h}" rx="6" fill="#fff" stroke="{c}" stroke-width="1.5"/>')
    boxes.append(f'<path d="M{x},{y + 6} a6,6 0 0 1 6,-6 h{BOX_W - 12} a6,6 0 0 1 6,6 v{HEAD_H - 6} h-{BOX_W} z" fill="{c}"/>')
    boxes.append(f'<text x="{x + 10}" y="{y + 19}" class="th">{esc(n)}</text>')
    boxes.append(f'<text x="{x + BOX_W - 10}" y="{y + 19}" class="tc" text-anchor="end">{len(tables[n])} cols</text>')
    for i, col in enumerate(tables[n]):
        ry = y + HEAD_H + ROW_H * i + 3
        if i % 2:
            boxes.append(f'<rect x="{x + 1}" y="{ry}" width="{BOX_W - 2}" height="{ROW_H}" fill="#f8fafc"/>')
        key = 'PK' if col['pk'] else ('FK' if (n, col['name']) in fk_cols else ('UQ' if col['unique'] else ''))
        kc = {'PK': '#b45309', 'FK': '#2563eb', 'UQ': '#059669'}.get(key, '#000')
        cls = 'cn pk' if col['pk'] else 'cn'
        boxes.append(f'<text x="{x + 8}" y="{ry + 12.5}" class="k" fill="{kc}">{key}</text>')
        boxes.append(f'<text x="{x + 32}" y="{ry + 12.5}" class="{cls}">{esc(col["name"])}{"" if col["notnull"] or col["pk"] else "?"}</text>')
        boxes.append(f'<text x="{x + BOX_W - 8}" y="{ry + 12.5}" class="ty" text-anchor="end">{esc(col["type"])}</text>')
    boxes.append('</g>')

group_svg = []
for title, c, x, y, w, h in groups:
    group_svg.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{c}" fill-opacity="0.06" '
                     f'stroke="{c}" stroke-opacity="0.45" stroke-dasharray="6 4"/>')
    group_svg.append(f'<text x="{x + 12}" y="{y + 19}" class="gt" fill="{c}">{esc(title)}</text>')

ncols = sum(len(v) for v in tables.values())
header = f'''
<text x="{MARGIN_X - 14}" y="56" class="title">Smart Vehicle Service &amp; Maintenance Booking: Database Schema</text>
<text x="{MARGIN_X - 14}" y="88" class="sub">MySQL (MariaDB) · {len(tables)} tables · {ncols} columns · {len(refs)} foreign keys · generated from docs/smart_vehicle_service_schema.dbml (matches backend/sql/schema.sql)</text>
<g transform="translate({WIDTH - 760},34)">
  <rect width="700" height="78" rx="8" fill="#f8fafc" stroke="#cbd5e1"/>
  <text x="14" y="22" class="lg"><tspan fill="#b45309" font-weight="700">PK</tspan> primary key   <tspan fill="#2563eb" font-weight="700">FK</tspan> foreign key   <tspan fill="#059669" font-weight="700">UQ</tspan> unique   <tspan font-weight="700">name?</tspan> nullable column</text>
  <path d="M16,48 L60,48" stroke="#334155" stroke-width="1.6"/>
  {end_marker(60, 48, -1, False, '#334155')}{end_marker(16, 48, 1, True, '#334155')}
  <text x="72" y="52" class="lg">many-to-one (crow's foot on the many side)</text>
  <path d="M380,48 L430,48" stroke="#94a3b8" stroke-width="1.1"/>
  <text x="440" y="52" class="lg">links to users drawn in grey</text>
  <text x="14" y="70" class="lg">Links between tables in the same column loop out on the left side.</text>
</g>'''

page = f'''<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Database schema</title>
<style>
  @page {{ size: {WIDTH}px {HEIGHT}px; margin: 0; }}
  html, body {{ margin: 0; padding: 0; background: #fff; }}
  svg {{ display: block; font-family: "Segoe UI", Arial, sans-serif; }}
  .title {{ font-size: 34px; font-weight: 700; fill: #0f172a; }}
  .sub {{ font-size: 17px; fill: #475569; }}
  .lg {{ font-size: 14px; fill: #334155; white-space: pre; }}
  .gt {{ font-size: 15px; font-weight: 700; letter-spacing: .3px; }}
  .th {{ font-size: 14.5px; font-weight: 700; fill: #fff; }}
  .tc {{ font-size: 11px; fill: #fff; opacity: .85; }}
  .k {{ font-size: 9.5px; font-weight: 700; }}
  .cn {{ font-size: 12px; fill: #0f172a; }}
  .pk {{ font-weight: 700; }}
  .ty {{ font-size: 11px; fill: #64748b; }}
</style></head>
<body>
<svg xmlns="http://www.w3.org/2000/svg" width="{WIDTH}" height="{HEIGHT}" viewBox="0 0 {WIDTH} {HEIGHT}">
<rect width="100%" height="100%" fill="#fff"/>
{header}
{''.join(group_svg)}
<g>{''.join(edges_users)}</g>
<g>{''.join(edges_other)}</g>
{''.join(boxes)}
</svg>
</body></html>'''
open(out, 'w', encoding='utf8').write(page)
print(f'{len(tables)} tables, {ncols} columns, {len(refs)} refs, page {WIDTH}x{HEIGHT}')
