"""Turn timber_piece.py renders into the app's two overlay layers, measure registration, and draw the contact sheet.

Per stage and exposure (light = dusk, dark = night), from OUT/<stage>/<variant>/{base,with,with_d*}.png and
OUT/<stage>/mask*.png:
  1. base/with/with_d* get the same edge post as the shipped stills (craft_post.py, then craft3_post.py).
  2. base is checked against the shipped lossless master (`--ref`, the 348ea141 PNGs) with repro_check.compare:
     the stop condition. Any shift or a mean difference over 0.05 levels fails the run (exit 1).
  3. piece layer  craft_piece_<stage>:        rgb = with, alpha = piece coverage (mask, holdout-cut) x with alpha
     shadow layer craft_piece_<stage>-shadow: rgb = with, alpha = where `with` differs from `base` (the piece's
                                              contact shadow and bounce), outside the piece, feathered
     Both are full 1206 canvases, the shipped still's frame, so they register by construction.
  4. Measurements (measurements.json): base vs master; master + shadow + piece vs `with` (the rendered truth);
     the piece layer's alpha centroid vs the piece's projected centre; and, for each drop frame, the rest piece layer
     translated by the projected drop offset vs the rendered drop frame (alpha IoU, centroid error).
  5. Catalog: Assets.xcassets/Craft/craft_piece_<stage>[-shadow].imageset/<name>_{light,dark}.png (3x, dark
     appearance), Contents.json mirroring the stage stills.
  6. contact.png: per stage x exposure, at the card's display size and 1 pt = 1 px: the shipped still, the still +
     piece, and a 3x zoom of the piece; dark rows with the app's night treatment simulated (see night()).

usage: .venv/bin/python timber_piece_post.py --renders OUT --ref REFDIR --catalog ../../Assets.xcassets/Craft \
           --qa QADIR [--contact QADIR/contact.png]
"""
import argparse, glob, json, os, shutil, subprocess, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SCR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCR)
import repro_check as RC

STAGES = ['started', 'frame70', 'framing', 'half', 'complete']
VARIANTS = ['light', 'dark']
CARD = {'light': (255, 255, 255), 'dark': (0x14, 0x1C, 0x3F)}      # backgroundSecondary (card), brand §2
SHADOW_LO, SHADOW_HI = 2.0, 10.0       # levels (0-255): `with` - `base` below LO is noise, above HI is all shadow


def rgba(p):
    return np.asarray(Image.open(p).convert('RGBA')).astype(np.float64)


def save(arr, p):
    os.makedirs(os.path.dirname(p), exist_ok=True)
    arr = arr.copy(); arr[np.round(arr[..., 3]) <= 0] = 0          # no colour under zero alpha: the PNGs stay small
    Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), 'RGBA').save(p, optimize=True)


def over(dst, src):
    """Straight-alpha src over dst (0-255 RGBA)."""
    sa, da = src[..., 3:4] / 255, dst[..., 3:4] / 255
    oa = sa + da * (1 - sa)
    rgb = (src[..., :3] * sa + dst[..., :3] * da * (1 - sa)) / np.maximum(oa, 1e-9)
    return np.dstack([rgb, oa * 255])


def premul_diff(x, y):
    """Max channel difference of two straight-alpha images, compared premultiplied (colour under alpha 0 is moot)."""
    px = np.dstack([x[..., :3] * x[..., 3:4] / 255, x[..., 3:4]]); py = np.dstack([y[..., :3] * y[..., 3:4] / 255, y[..., 3:4]])
    return np.abs(px - py).max(axis=2)


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)


def post_copy(src, dst):
    shutil.copyfile(src, dst)
    for s in ('craft_post.py', 'craft3_post.py'):
        subprocess.run([sys.executable, os.path.join(SCR, s), dst], check=True, stdout=subprocess.DEVNULL)


def centroid(a):
    w = a.sum()
    if w <= 0: return None
    yy, xx = np.mgrid[0:a.shape[0], 0:a.shape[1]]
    return float((xx * a).sum() / w), float((yy * a).sum() / w)


def shift_img(a, dx, dy):
    """Bilinear sub-pixel translation of a 2D array (what the app does when it offsets the layer)."""
    from numpy import floor
    h, w = a.shape
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float64)
    sx, sy = xx - dx, yy - dy
    x0, y0 = np.floor(sx).astype(int), np.floor(sy).astype(int); fx, fy = sx - x0, sy - y0
    def g(y, x):
        ok = (x >= 0) & (x < w) & (y >= 0) & (y < h)
        return np.where(ok, a[np.clip(y, 0, h - 1), np.clip(x, 0, w - 1)], 0)
    return (g(y0, x0) * (1 - fx) * (1 - fy) + g(y0, x0 + 1) * fx * (1 - fy) + g(y0 + 1, x0) * (1 - fx) * fy
            + g(y0 + 1, x0 + 1) * fx * fy)


def contents(name):
    return {"images": [
        {"filename": f"{name}_light.png", "idiom": "universal", "scale": "3x"},
        {"appearances": [{"appearance": "luminosity", "value": "dark"}], "filename": f"{name}_dark.png",
         "idiom": "universal", "scale": "3x"}],
        "info": {"author": "xcode", "version": 1}}


def process(a):
    work = os.path.join(a.qa, 'post'); os.makedirs(work, exist_ok=True)
    meas, sheet_rows, ok = {}, [], True
    for st in a.stages.split(','):
        sdir = os.path.join(a.renders, st)
        mask = rgba(os.path.join(sdir, 'mask.png'))[..., 3] / 255
        for v in VARIANTS:
            vdir = os.path.join(sdir, v); key = f'{st}_{v}'; m = {}
            info = json.load(open(os.path.join(vdir, 'piece.json')))
            files = {}
            for n in ['base', 'with'] + [f'with_d{d["d"]:g}' for d in info['drops']]:
                files[n] = os.path.join(work, f'{key}_{n}.png'); post_copy(os.path.join(vdir, n + '.png'), files[n])
            ref_p = os.path.join(a.ref, f'craft_{st}-unlit_{v}.png')
            m['base_vs_shipped'] = RC.compare(ref_p, files['base'])
            if m['base_vs_shipped']['shift_px'] != (0.0, 0.0) or m['base_vs_shipped']['mean_rgba'] > 0.05:
                print('STOP: re-render drifted from the shipped still', key, m['base_vs_shipped']); ok = False
            ref, base, wth = rgba(ref_p), rgba(files['base']), rgba(files['with'])
            # piece layer
            # over the house (shipped alpha 1) the piece's alpha is its holdout coverage; where it stands against the
            # clear canvas (a rafter tip in the sky) `with` alpha already is its coverage: alpha over alpha solved for it
            ba, wa = ref[..., 3] / 255, wth[..., 3] / 255
            sky = np.clip((wa - ba) / np.maximum(1 - ba, 1e-3), 0, 1)
            pa = np.where(ba >= 0.98, mask * wa, np.where(mask > 0.002, np.maximum(sky, 0), 0))
            pa = np.where((ba < 0.98) & (ba > 0.02) & (mask > 0.002), np.maximum(mask * wa, sky), pa)
            piece = np.dstack([wth[..., :3], pa * 255])
            # shadow layer: what the piece changes around itself (contact shadow, bounce), never the piece itself
            d = np.abs(wth - base).max(axis=2)
            s = smooth(d, SHADOW_LO, SHADOW_HI)
            near = np.asarray(Image.fromarray((mask > 0.002).astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(61))) > 0
            s = s * near                                         # only near the piece: far-off differences are noise
            s = np.asarray(Image.fromarray((s * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))
                           .filter(ImageFilter.GaussianBlur(1.0))).astype(np.float64) / 255
            # the shadow layer also carries the piece's soft edge pixels (mask < 0.98) so that at rest
            # still + shadow + piece reproduces the render; the app fades it in as the piece lands, so that edge never
            # shows while the piece is away
            sa = s * (1 - (mask > 0.98)) * wth[..., 3] / 255
            sa = np.where((ba < 0.98) & (mask > 0.002), 0, sa)          # piece edges on the clear canvas belong to the piece layer
            shadow = np.dstack([wth[..., :3], sa * 255])
            resettle = info.get('resettle', st == 'complete')
            if resettle:
                shadow[..., 3] = 0                               # the piece was already there: nothing new to shade
            name = f'craft_piece_{st}'
            wo_src = os.path.join(vdir, 'without.png')
            if resettle and os.path.exists(wo_src):
                # gap layer: the house with the piece away, only where that differs from the still. The app draws it
                # over the still while the piece is in flight and hides it as the piece lands. Over-compositing can
                # not erase: where the piece stood against the clear canvas the still keeps it (counted below).
                files['without'] = os.path.join(work, f'{key}_without.png'); post_copy(wo_src, files['without'])
                wo = rgba(files['without'])
                g = premul_diff(wo, base)
                ga = smooth(g, SHADOW_LO, SHADOW_HI) * near
                ga = np.asarray(Image.fromarray((ga * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))
                                .filter(ImageFilter.GaussianBlur(0.7))).astype(np.float64) / 255
                ga = ga * wo[..., 3] / 255
                # cut layer: where the still is more opaque than the house without the piece (the piece against the
                # clear canvas), over-compositing cannot erase. The app draws `-cut` with .destinationOut on the
                # still (inside one compositing group), then `-gap` over it; there the gap carries the exact
                # without-pixels.
                cut = ((ref[..., 3] - wo[..., 3]) > 0.02 * 255) & near
                cut = np.asarray(Image.fromarray(cut.astype(np.uint8) * 255).filter(ImageFilter.MaxFilter(3))) > 0
                ga = np.where(cut, wo[..., 3] / 255, ga)
                gap = np.dstack([wo[..., :3], ga * 255])
                save(gap, os.path.join(a.catalog, name + '-gap.imageset', f'{name}-gap_{v}.png'))
                cutimg = np.zeros_like(ref); cutimg[..., 3] = cut * 255
                save(cutimg, os.path.join(a.catalog, name + '-cut.imageset', f'{name}-cut_{v}.png'))
                cutref = ref.copy(); cutref[cut] = 0
                gapc = over(cutref, gap)
                region = (ga > 0.1) | cut
                m['gap'] = dict(px=int((ga > 0.1).sum()), cut_px=int(cut.sum()),
                                vs_without_mean=round(float(premul_diff(gapc, wo)[region].mean()), 3),
                                vs_without_p99=round(float(np.percentile(premul_diff(gapc, wo)[region], 99)), 2),
                                unerased_px=int(((gapc[..., 3] > 128) & (wo[..., 3] < 128)).sum()))
                for nm in (name + '-gap', name + '-cut'):
                    with open(os.path.join(a.catalog, nm + '.imageset', 'Contents.json'), 'w') as f:
                        f.write(json.dumps(contents(nm), indent=2) + '\n')
            save(piece, os.path.join(a.catalog, name + '.imageset', f'{name}_{v}.png'))
            save(shadow, os.path.join(a.catalog, name + '-shadow.imageset', f'{name}-shadow_{v}.png'))
            # registration: shipped still + shadow + piece against the rendered truth
            comp = over(over(ref, shadow), piece)
            region = (pa > 0.002) | (sa > 0.002)
            diff = premul_diff(comp, wth)
            m['composite_vs_render'] = dict(region_px=int(region.sum()), max=int(diff[region].max()),
                                            mean=round(float(diff[region].mean()), 3),
                                            p99=round(float(np.percentile(diff[region], 99)), 2),
                                            outside_changed_px=int((premul_diff(comp, ref)[~region] > 0.5).sum()))
            m['composite_shift_px'] = RC.shift(comp[..., 3] * 0 + comp[..., :3].mean(axis=2) * region,
                                                wth[..., :3].mean(axis=2) * region)
            c = centroid(pa); rc = info['rest_center_px']
            ys, xs = np.nonzero(pa > 0.5)
            m['piece'] = dict(source=info['source'], note=info['note'], coverage_px=round(float(pa.sum()), 1),
                              bbox_px=[int(xs.min()), int(ys.min()), int(xs.max()), int(ys.max())],
                              alpha_centroid_px=[round(c[0], 2), round(c[1], 2)],
                              projected_centre_px=[round(rc[0], 2), round(rc[1], 2)],
                              shadow_px=int((sa > 0.1).sum()), shadow_max_darkening=int(d[(sa > 0.1)].max()) if (sa > 0.1).any() else 0)
            if resettle:
                # the piece is already in the shipped still: its layer must sit on it with zero drift
                core = pa > 0.99
                m['complete_board_vs_shipped'] = dict(
                    mean=round(float(np.abs(piece[..., :3] - ref[..., :3])[core].mean()), 3),
                    max=int(np.abs(piece[..., :3] - ref[..., :3])[core].max()),
                    shift_px=RC.shift(ref[..., :3].mean(axis=2) * core, piece[..., :3].mean(axis=2) * core))
            # the drop: rest layer translated along the projected axis vs the rendered drop frame
            m['drops'] = []
            for dd in info['drops']:
                mk = rgba(os.path.join(sdir, f'mask_d{dd["d"]:g}.png'))[..., 3] / 255
                wd = rgba(files[f'with_d{dd["d"]:g}'])
                truth = mk * wd[..., 3] / 255
                ox, oy = dd['offset_px']
                moved = shift_img(pa, ox, oy)
                inter = np.minimum(moved, truth).sum(); union = np.maximum(moved, truth).sum()
                ct, cm = centroid(truth), centroid(moved)
                m['drops'].append(dict(d_m=dd['d'], offset_px=[round(ox, 2), round(oy, 2)],
                                       iou=round(float(inter / union), 3),
                                       centroid_err_px=round(float(np.hypot(ct[0] - cm[0], ct[1] - cm[1])), 2)))
            meas[key] = m
            print(key, json.dumps({k: m[k] for k in ('base_vs_shipped', 'composite_vs_render', 'composite_shift_px')}), flush=True)
            sheet_rows.append((st, v, ref, comp, m['piece']['bbox_px']))
        for n in (f'craft_piece_{st}', f'craft_piece_{st}-shadow'):
            with open(os.path.join(a.catalog, n + '.imageset', 'Contents.json'), 'w') as f:
                f.write(json.dumps(contents(n), indent=2) + '\n')
    with open(os.path.join(a.qa, 'measurements.json'), 'w') as f: json.dump(meas, f, indent=1)
    contact(sheet_rows, a.contact or os.path.join(a.qa, 'contact.png'))
    return ok


def night(img, st):
    """RentalTileHouse's dark treatment, simulated on a straight-alpha image: `.brightness(nightLift)` then the unlit
    image added onto itself (plus-lighter) at `nightExposure`. Framing stages: lift 0, exposure 0.12; else 0.065, 0.30."""
    framing = st in ('started', 'frame70', 'framing')
    lift, expo = (0.0, 0.12) if framing else (0.065, 0.30)
    out = img.copy()
    rgb = np.clip(out[..., :3] + lift * 255, 0, 255)
    out[..., :3] = np.clip(rgb + expo * img[..., :3], 0, 255)
    return out


def contact(rows, out):
    """Per stage x exposure: the still and the still + piece at the card's display size (house 132 pt wide, art side
    138.6 pt, shown @3x = 416 px), both again at 1 pt = 1 px (139 px), and a 3x zoom of the piece (still | + piece).
    Dark rows carry the app's night treatment (`night()`), on the card colour #141C3F; light rows on #FFFFFF."""
    D = 416                      # display size @3x: 132 pt card house -> 138.6 pt art side
    S = 139                      # the same at 1 pt = 1 px
    Z = 300                      # zoom tiles
    head, gap = 34, 10
    W = gap + 2 * (D + gap) + (S + gap) + 2 * (Z + gap)
    Hh = head + len(rows) * (D + gap) + gap
    sheet = Image.new('RGB', (W, Hh), (236, 236, 236))
    dr = ImageDraw.Draw(sheet)
    try: font = ImageFont.truetype('/System/Library/Fonts/SFNS.ttf', 15)
    except Exception: font = ImageFont.load_default()
    xs = [gap, gap + D + gap, gap + 2 * (D + gap), gap + 2 * (D + gap) + S + gap, gap + 2 * (D + gap) + S + gap + Z + gap]
    for x, t in zip(xs, ['shipped still (card size @3x)', 'still + piece + shadow (card size @3x)', '1 pt = 1 px',
                         '3x zoom: still', '3x zoom: + piece']):
        dr.text((x, 9), t, fill=(30, 30, 30), font=font)
    for r, (st, v, ref, comp, bb) in enumerate(rows):
        y = head + r * (D + gap)
        bg = np.zeros_like(ref); bg[..., :3] = CARD[v]; bg[..., 3] = 255
        if v == 'dark': ref, comp = night(ref, st), night(comp, st)
        a = Image.fromarray(over(bg, ref).astype(np.uint8)).convert('RGB')
        b = Image.fromarray(over(bg, comp).astype(np.uint8)).convert('RGB')
        aD, bD = a.resize((D, D), Image.LANCZOS), b.resize((D, D), Image.LANCZOS)
        sheet.paste(aD, (xs[0], y)); sheet.paste(bD, (xs[1], y))
        sheet.paste(a.resize((S, S), Image.LANCZOS), (xs[2], y)); sheet.paste(b.resize((S, S), Image.LANCZOS), (xs[2], y + S + gap))
        # 3x zoom of the display tile: a Z/3 square around the piece, scaled 3x
        k = D / ref.shape[1]
        cx, cy = (bb[0] + bb[2]) / 2 * k, (bb[1] + bb[3]) / 2 * k
        h = Z / 3 / 2
        box = (int(round(cx - h)), int(round(cy - h)), int(round(cx + h)), int(round(cy + h)))
        sheet.paste(aD.crop(box).resize((Z, Z), Image.NEAREST), (xs[3], y))
        sheet.paste(bD.crop(box).resize((Z, Z), Image.NEAREST), (xs[4], y))
        dr.text((xs[0] + 6, y + 6), f'{st} · {v}', fill=(240, 240, 240) if v == 'dark' else (30, 30, 30), font=font)
    sheet.save(out, optimize=True)
    print('CONTACT', out)


if __name__ == '__main__':
    ap = argparse.ArgumentParser()
    for k in ('--renders', '--ref', '--catalog', '--qa'): ap.add_argument(k, required=True)
    ap.add_argument('--contact', default=''); ap.add_argument('--stages', default=','.join(STAGES))
    a = ap.parse_args()
    a.renders, a.ref, a.catalog, a.qa = (os.path.abspath(os.path.expanduser(x)) for x in (a.renders, a.ref, a.catalog, a.qa))
    sys.exit(0 if process(a) else 1)
