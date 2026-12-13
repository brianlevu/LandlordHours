"""Compare re-rendered Craft stills against the shipped lossless masters (stop condition for any add-on layer).

For each pair: the sub-pixel shift of the alpha silhouette (phase correlation), and RGBA differences
(max, mean, share of pixels off by more than 2 and 8 levels on 0-255, on pixels where either alpha > 8).
usage: python3 repro_check.py --ref DIR --new DIR [names...]      (names like craft_half-unlit_light; default: all in --new)
"""
import argparse, glob, json, os
import numpy as np
from PIL import Image


def load(p):
    return np.asarray(Image.open(p).convert('RGBA')).astype(np.float64)


def shift(a, b):
    """Phase-correlation shift (dy, dx) in pixels that best maps b onto a, with parabolic sub-pixel refinement."""
    A = np.fft.fft2(a - a.mean()); B = np.fft.fft2(b - b.mean())
    R = A * np.conj(B); R /= np.abs(R) + 1e-12
    r = np.real(np.fft.ifft2(R))
    iy, ix = np.unravel_index(np.argmax(r), r.shape)
    h, w = r.shape

    def sub(c, m, n):
        y0, y1 = r[(c[0] - 1) % h, c[1]], r[(c[0] + 1) % h, c[1]]
        x0, x1 = r[c[0], (c[1] - 1) % w], r[c[0], (c[1] + 1) % w]
        y = m; x = n
        dy = (y0 - y1) / (2 * (y0 - 2 * r[c] + y1)) if (y0 - 2 * r[c] + y1) else 0
        dx = (x0 - x1) / (2 * (x0 - 2 * r[c] + x1)) if (x0 - 2 * r[c] + x1) else 0
        return y + dy, x + dx
    dy, dx = sub((iy, ix), iy, ix)
    if dy > h / 2: dy -= h
    if dx > w / 2: dx -= w
    return round(float(dy), 3), round(float(dx), 3)


def compare(ref, new):
    a, b = load(ref), load(new)
    m = (a[..., 3] > 8) | (b[..., 3] > 8)
    d = np.abs(a - b)
    dm = d[m]
    return dict(
        shift_px=shift(a[..., 3], b[..., 3]),
        max=int(d.max()), mean_rgba=round(float(dm.mean()), 3),
        over2=round(float((dm.max(axis=1) > 2).mean()), 4), over8=round(float((dm.max(axis=1) > 8).mean()), 4),
        alpha_max=int(d[..., 3].max()), alpha_over8=round(float((d[..., 3][m] > 8).mean()), 4),
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', required=True); ap.add_argument('--new', required=True)
    ap.add_argument('names', nargs='*')
    a = ap.parse_args()
    names = a.names or sorted(os.path.basename(p)[:-4] for p in glob.glob(os.path.join(a.new, 'craft_*.png')))
    out = {}
    for n in names:
        out[n] = compare(os.path.join(a.ref, n + '.png'), os.path.join(a.new, n + '.png'))
        print(n, json.dumps(out[n]), flush=True)
    return out


if __name__ == '__main__':
    main()
