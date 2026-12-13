"""How much the small-win piece shows in motion at the Log time card (the in-app check, offline).

Composes the card house the way RentalTileHouse + RentalTilePiece draw it (132 pt card, 3x: tile 396 px wide, art
side 1.05 x width, centre and ground from `RentalTileHouse.art`), in light and in dark (night treatment on every
layer), for two moments:
  rest : still + shadow layer + piece layer at its rest place
  p30  : still + gap layer (re-settle stages only) + piece layer 70% of its start offset away (30% of the travel done),
         piece opacity 0.6 (the 0.12 s fade-in at that time), shadow 0
and reports the share of tile pixels whose colour differs by more than --threshold levels (the "house-crop diff").
Acceptance (round 2): every stage >= 0.5 x framing's value, per exposure.

usage: python3 motion_check.py --catalog Assets.xcassets/Craft --ref REFDIR --pieces RENDERS [--out DIR] [--json F]
  RENDERS/<stage>/light/piece.json gives each stage's start offset (drops[0].offset_px at res).
"""
import argparse, json, os, sys
import numpy as np
from PIL import Image

STAGES = ['started', 'frame70', 'framing', 'half', 'complete']
CARD = {'light': (255, 255, 255), 'dark': (0x14, 0x1C, 0x3F)}
W_PT, SCALE, HEIGHT_RATIO, ART_CX, ART_BOTTOM, PX = 132, 1.05, 0.95, 0.5165, 0.94, 3


def night_params(st):
    return (0.0, 0.12) if st in ('started', 'frame70', 'framing') else (0.065, 0.30)


def premul_resized(path, side):
    im = np.asarray(Image.open(path).convert('RGBA')).astype(np.float64) / 255
    a = im[..., 3:4]; pm = np.dstack([im[..., :3] * a, a])
    out = np.dstack([np.asarray(Image.fromarray(pm[..., i].astype(np.float32), 'F').resize((side, side), Image.LANCZOS))
                     for i in range(4)])
    return np.clip(out, 0, 1)


def night(pm, st, dark):
    if not dark: return pm
    lift, expo = night_params(st)
    a = pm[..., 3:4]
    rgb = np.clip(pm[..., :3] + lift * a, 0, a)              # .brightness on a premultiplied layer
    add = np.clip(rgb + expo * pm[..., :3], 0, None)         # plus-lighter self add (premultiplied)
    out = np.dstack([add, np.clip(a + expo * a, 0, 1)])
    out[..., :3] = np.minimum(out[..., :3], out[..., 3:4])
    return out


def shift(pm, dx, dy):
    h, w = pm.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float64)
    sx, sy = xx - dx, yy - dy
    x0, y0 = np.floor(sx).astype(int), np.floor(sy).astype(int); fx, fy = (sx - x0)[..., None], (sy - y0)[..., None]
    def g(y, x):
        ok = ((x >= 0) & (x < w) & (y >= 0) & (y < h))[..., None]
        return np.where(ok, pm[np.clip(y, 0, h - 1), np.clip(x, 0, w - 1)], 0)
    return g(y0, x0) * (1 - fx) * (1 - fy) + g(y0, x0 + 1) * fx * (1 - fy) + g(y0 + 1, x0) * (1 - fx) * fy + g(y0 + 1, x0 + 1) * fx * fy


def over(dst, src, opacity=1.0):
    s = src * opacity
    return s + dst * (1 - s[..., 3:4])


def tile(layers, v):
    """layers: [(premul side x side, dx, dy, opacity)] -> the card tile (RGB 0-1)."""
    w = W_PT * PX; h = int(round(w * HEIGHT_RATIO)); side = layers[0][0].shape[0]
    cx = w / 2 - side * (ART_CX - 0.5); cy = h - side * (ART_BOTTOM - 0.5)
    ox, oy = cx - side / 2, cy - side / 2
    canvas = np.zeros((h, w, 4)); canvas[..., :3] = np.array(CARD[v]) / 255; canvas[..., 3] = 1
    for pm, dx, dy, op in layers:
        big = np.zeros((h, w, 4))
        x0, y0 = int(np.floor(ox)), int(np.floor(oy))
        sub = shift(pm, dx + (ox - x0), dy + (oy - y0))
        xs0, ys0 = max(0, x0), max(0, y0); xs1, ys1 = min(w, x0 + side), min(h, y0 + side)
        big[ys0:ys1, xs0:xs1] = sub[ys0 - y0:ys1 - y0, xs0 - x0:xs1 - x0]
        canvas = over(canvas, big, op)
    return canvas[..., :3]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--catalog', required=True); ap.add_argument('--ref', required=True); ap.add_argument('--pieces', required=True)
    ap.add_argument('--threshold', type=float, default=8.0); ap.add_argument('--out', default=''); ap.add_argument('--json', default='')
    ap.add_argument('--stages', default=','.join(STAGES)); ap.add_argument('--contact', default=''); ap.add_argument('--pieces-framing', default='')
    a = ap.parse_args()
    side = int(round(W_PT * PX * SCALE))
    res = {}
    for st in a.stages.split(','):
        pdir = a.pieces_framing if (st == 'framing' and a.pieces_framing) else a.pieces
        info = json.load(open(os.path.join(pdir, st, 'light', 'piece.json')))
        k = side / info['res']
        sx, sy = info['drops'][0]['offset_px']; sx, sy = sx * k * 0.7, sy * k * 0.7
        for v in ('light', 'dark'):
            dark = v == 'dark'
            n = f'craft_piece_{st}'
            still = night(premul_resized(os.path.join(a.ref, f'craft_{st}-unlit_{v}.png'), side), st, dark)
            piece = night(premul_resized(os.path.join(a.catalog, n + '.imageset', f'{n}_{v}.png'), side), st, dark)
            shad = night(premul_resized(os.path.join(a.catalog, n + '-shadow.imageset', f'{n}-shadow_{v}.png'), side), st, dark)
            gp = os.path.join(a.catalog, n + '-gap.imageset', f'{n}-gap_{v}.png')
            rest = tile([(still, 0, 0, 1), (shad, 0, 0, 1), (piece, 0, 0, 1)], v)
            cp = os.path.join(a.catalog, n + '-cut.imageset', f'{n}-cut_{v}.png')
            moving = still
            if os.path.exists(cp):                               # .destinationOut on the still
                moving = still * (1 - premul_resized(cp, side)[..., 3:4])
            lay = [(moving, 0, 0, 1)]
            if os.path.exists(gp): lay.append((night(premul_resized(gp, side), st, dark), 0, 0, 1))
            lay.append((piece, sx, sy, 0.6))
            p30 = tile(lay, v)
            d = np.abs(p30 - rest).max(axis=2) * 255
            res[f'{st}_{v}'] = dict(changed_pct=round(float((d > a.threshold).mean() * 100), 3), mean=round(float(d.mean()), 3),
                                    offset_pt=[round(sx / PX / 0.7, 2), round(sy / PX / 0.7, 2)], gap=os.path.exists(gp))
            if a.out:
                os.makedirs(a.out, exist_ok=True)
                Image.fromarray((np.hstack([rest, p30]) * 255).clip(0, 255).astype(np.uint8)).save(os.path.join(a.out, f'{st}_{v}.png'))
            print(st, v, json.dumps(res[f'{st}_{v}']), flush=True)
    for v in ('light', 'dark'):
        f = res.get(f'framing_{v}', {}).get('changed_pct')
        if f:
            for st in a.stages.split(','):
                r = res[f'{st}_{v}']; r['vs_framing'] = round(r['changed_pct'] / f, 2); r['pass'] = r['changed_pct'] >= 0.5 * f
    if a.json: json.dump(res, open(a.json, 'w'), indent=1)
    if a.contact and a.out:
        append_contact(a.contact, a.out, a.stages.split(','), res)
    return res


def append_contact(path, out, stages, res):
    """Add an 'in motion' band to the contact sheet: per stage and exposure, rest | 30% of the travel (card @3x)."""
    from PIL import ImageDraw
    sheet = Image.open(path).convert('RGB')
    tiles = [(f'{st} {v}: rest | 30% travel  ({res[f"{st}_{v}"]["changed_pct"]}% px, {res[f"{st}_{v}"].get("vs_framing", "")}x framing)',
              Image.open(os.path.join(out, f'{st}_{v}.png')).convert('RGB')) for st in stages for v in ('light', 'dark')]
    tw, th = tiles[0][1].size; pad, head = 8, 20; cols = max(1, sheet.width // (tw + pad))
    rows = (len(tiles) + cols - 1) // cols
    band = Image.new('RGB', (sheet.width, 28 + rows * (th + head + pad)), (236, 236, 236))
    d = ImageDraw.Draw(band); d.text((6, 8), 'in motion at the 132 pt card (@3x): rest | piece 30% of the way in (gap layer on, shadow off)', fill=(40, 40, 40))
    for i, (label, im) in enumerate(tiles):
        x = (i % cols) * (tw + pad); y = 28 + (i // cols) * (th + head + pad)
        d.text((x + 4, y + 4), label, fill=(40, 40, 40)); band.paste(im, (x, y + head))
    outimg = Image.new('RGB', (sheet.width, sheet.height + band.height)); outimg.paste(sheet, (0, 0)); outimg.paste(band, (0, sheet.height))
    outimg.save(path)


if __name__ == '__main__':
    main()
