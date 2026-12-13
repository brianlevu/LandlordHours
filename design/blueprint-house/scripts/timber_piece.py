"""Log time "small win" (Brian, 2026-12-12): ONE timber piece built into the shipped Craft house, per stage and exposure.

Runs on top of craft5.py (the shipped sculpt pass: same build, camera pin, rig and palette), so every render is the
shipped still's own camera, resolution, light and shadow. Nothing about the house art changes; the piece is an
added layer.

The piece per stage (the next thing the build would add, on a wall that faces the camera; of the candidates the
house barely hides at rest and never hides along the slide, the one that shows most; see choose()):
  started  : the next ground-storey bays or rim joists after p 0.35 (picks the front rim joist, frame_046)
  frame70  : the next upper-storey studs after p 0.70 on the front/left walls (picks a left-wall stud)
  framing  : the camera-side rafter sitting on the front gable wall (rafter_m01), one of the first roof pieces
  half     : a camera-facing board of the next siding row (row t > 0.45)
  complete : nothing is left to build, so one existing siding board of the course just above the ground-floor
             windows re-settles into its own slot (at rest the house is pixel-identical to the shipped still)
Slide axis: studs, joists and boards come in along their wall's outward normal; the rafter drops along world -Z.
The piece is a sub-mesh (one box) copied from the house's own object: same material, UVs, bevel and light links.

Per stage it renders, into OUT/<stage>/:
  mask.png            the piece's coverage, every other object a holdout (geometry only, shared by both exposures)
  mask_d<d>.png       the same with the piece moved d metres out along its slide axis (the in-between frames)
and per exposure OUT/<stage>/<variant>/:
  base.png            the house as shipped (unlit windows; regression-checked against the shipped master)
  with.png            the house with the piece built in (its contact shadow falls on the house)
  with_d<d>.png       the piece d metres out along its slide axis
  piece.json          the piece's object, slide axis, projected rest centre and the projected slide offsets (pixels at --res)
timber_piece_post.py turns these into the app layers, the measurements and the contact sheet.

usage (bpy 5.0.1 venv, headless; LH_CC0_DIR points at the fetch_ph.py textures):
  .venv/bin/python timber_piece.py --out DIR [--stages started,frame70,framing,half,complete] [--variants light,dark]
"""
import argparse, json, math, os, sys, time
SCR = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, SCR)
import bpy, bmesh
from mathutils import Vector
import craft5 as F5
T, K, H, C = F5.T, F5.K, F5.H, F5.C

STAGES = ['started', 'frame70', 'framing', 'half', 'complete']
DROPS = (0.9, 0.4, 0.12)        # metres out along the slide axis for the in-between frames (start, mid, settle)
VISIBLE_WALLS = ('front', 'left')
NORMAL = {'front': (0, -1, 0), 'left': (-1, 0, 0)}   # outward wall normals: studs and boards slide in along them
NEXT_STUDS = 12
FRAME_GROUPS = {'started': ('wall0', 'joist'), 'frame70': ('wall1',)}   # never a stud on a storey with no floor yet
REST_VISIBLE, PATH_VISIBLE = 0.85, 0.92
REST_VISIBLE_LAPPED = 0.65    # complete: a finished board's top 4 cm sit under the course above (lap siding)                 # framing stages: pick among the next few bays on camera-facing walls


# ------------------------------------------------------------------ geometry helpers

def components(me):
    """Face index sets of the mesh's connected pieces (each house box is one)."""
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    seen, out = set(), []
    for f in bm.faces:
        if f.index in seen: continue
        stack, comp = [f], set()
        while stack:
            g = stack.pop()
            if g.index in comp: continue
            comp.add(g.index)
            for e in g.edges:
                for h in e.link_faces:
                    if h.index not in comp: stack.append(h)
        seen |= comp; out.append(sorted(comp))
    bm.free()
    return out


def comp_points(ob, comp):
    me = ob.data
    vs = {v for fi in comp for v in me.polygons[fi].vertices}
    return [ob.matrix_world @ me.vertices[v].co for v in vs]


def project(p):
    from bpy_extras.object_utils import world_to_camera_view
    sc = bpy.context.scene; v = world_to_camera_view(sc, sc.camera, Vector(p)); R = sc.render.resolution_x
    return (v.x * R, (1 - v.y) * R)


def screen_extent(pts):
    pp = [project(p) for p in pts]
    xs, ys = [p[0] for p in pp], [p[1] for p in pp]
    return max(xs) - min(xs), max(ys) - min(ys)


def on_wall(pts, wall):
    c = sum(pts, Vector()) / len(pts)
    if wall == 'front': return c.y < -2.38
    if wall == 'left': return c.x < -2.58
    return False


def sub_object(src, comp, name):
    """A new object holding only the faces in `comp` of `src` (UVs, materials, modifiers and props kept)."""
    bm = bmesh.new(); bm.from_mesh(src.data); bm.faces.ensure_lookup_table()
    keep = set(comp)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context='FACES')
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    for m in src.data.materials: me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    ob.matrix_world = src.matrix_world.copy()
    for m in src.modifiers:
        n = ob.modifiers.new(m.name, m.type)
        for k in ('width', 'segments', 'limit_method', 'angle_limit', 'use_clamp_overlap', 'harden_normals', 'profile'):
            if hasattr(m, k): setattr(n, k, getattr(m, k))
    for k in ('stage_req', 't', 'role', 'kind', 'mats'):
        if k in src: ob[k] = src[k]
    bpy.context.scene.collection.objects.link(ob)
    C.model_collection().objects.link(ob)          # the dusk key, rims and moon rim only light this collection
    return ob


def remove_faces(ob, comp):
    """Replace ob's mesh with a copy minus `comp` (complete stage: the board leaves its row and becomes the piece)."""
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.faces.ensure_lookup_table()
    keep = set(comp)
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index in keep], context='FACES')
    old = ob.data
    me = bpy.data.meshes.new(old.name + '_less'); bm.to_mesh(me); bm.free()
    for m in old.materials: me.materials.append(m)
    ob.data = me
    return old


# ------------------------------------------------------------------ piece choice

def wall_of(pts):
    for w in VISIBLE_WALLS:
        if on_wall(pts, w): return w
    return None


def candidates(stage):
    """[(source object, component faces, slide axis, note)] for the stage, in build order."""
    st = C.STATES[stage]; out = []
    if stage in ('started', 'frame70'):
        p = st['p']
        for o in sorted((o for o in H.OBJS if o['kind'] == 'frame' and o['t'] > p + 1e-9), key=lambda o: o['t']):
            _, _, grp, wall = o.name.split('_', 3)
            if grp not in FRAME_GROUPS[stage] or wall not in VISIBLE_WALLS: continue
            for comp in components(o.data):
                pts = comp_points(o, comp); zs = [q.z for q in pts]
                if grp == 'joist':                              # the rim joist on top of this storey's wall
                    out.append((o, comp, NORMAL[wall], f'rim joist on the {wall} wall ({o.name}, t {o["t"]:.3f} > p {p})'))
                    break
                if max(zs) - min(zs) > 1.5:                     # a full stud, not a plate or header
                    out.append((o, comp, NORMAL[wall], f'stud of an upcoming framing bay on the {wall} wall ({o.name}, t {o["t"]:.3f} > p {p})'))
                    break
            if len(out) == NEXT_STUDS: break
    elif stage == 'framing':
        for n in ('rafter_m01',):                            # on the front gable wall (m00 floats in the overhang)
            o = bpy.data.objects[n]
            for comp in components(o.data):
                out.append((o, comp, (0, 0, 1), f'rafter of the front roof pair ({n}), one of the first roof pieces'))
    else:
        rows = sorted((o for o in H.OBJS if o['kind'] == 'siding'), key=lambda o: o['t'])
        if stage == 'half':
            rows = [o for o in rows if o['t'] > st['p'] + 1e-9][:1]; walls = VISIBLE_WALLS
            note = 'board of the next siding row'
        else:
            # boards of the full-length course just above the ground-floor windows
            rows = [o for o in rows if H.F + 2.2 < min(q.z for q in comp_points(o, range(len(o.data.polygons)))) < H.F + 2.6]
            walls = VISIBLE_WALLS; note = 'existing siding board re-settling into its own slot'
        for o in rows:
            for comp in components(o.data):
                pts = comp_points(o, comp); w = wall_of(pts)
                if w in walls and screen_extent(pts)[0] > 20 * bpy.context.scene.render.resolution_x / 1206:
                    out.append((o, comp, NORMAL[w], f'{note} on the {w} wall ({o.name}, t {o["t"]:.3f})'))
    return out


def coverage(piece, holdout):
    """Alpha sum of a quick low-res render of the piece: with the house as holdout (what shows) or alone (all of it)."""
    sc = bpy.context.scene
    saved = (sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.use_adaptive_sampling, sc.render.resolution_percentage)
    sc.cycles.samples = 4; sc.cycles.use_denoising = False; sc.cycles.use_adaptive_sampling = False
    sc.render.resolution_percentage = 34
    held = []
    for o in sc.objects:
        if o.type != 'MESH' or o == piece: continue
        if holdout and not o.name.startswith('shadow_catcher'):
            held.append((o, 'is_holdout', o.is_holdout)); o.is_holdout = True
        else:
            held.append((o, 'hide_render', o.hide_render)); o.hide_render = True
    fn = os.path.join(bpy.app.tempdir or '/tmp', '_lh_cov.png')
    C.render_to(fn)
    for o, k, v in held: setattr(o, k, v)
    sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.use_adaptive_sampling, sc.render.resolution_percentage = saved
    im = bpy.data.images.load(fn); px = list(im.pixels)[3::4]; bpy.data.images.remove(im)
    return float(sum(px))


def choose(stage, drops):
    """The candidate that shows most at rest, among those the house barely hides: >= REST_VISIBLE of its silhouette
    shows at rest (window casings overlap board ends) and >= PATH_VISIBLE at every slide offset, so the app can slide
    the rest layer in 2D without a wrong occlusion."""
    best = None
    for src, comp, axis, note in candidates(stage):
        piece = sub_object(src, comp, 'timber_probe'); old = None
        T.apply_state(C.STATES[stage], 'light', False)
        if stage == 'complete': old = remove_faces(src, comp)
        ratios, rest_vis = [], 0.0
        for d in (0.0,) + tuple(drops):
            piece.location = Vector(axis) * d
            free = coverage(piece, False); vis = coverage(piece, True)
            r = vis / free if free > 0 else 0.0; ratios.append(round(r, 3))
            if d == 0.0: rest_vis = vis
        if old is not None: src.data = old
        bpy.data.objects.remove(piece)
        ok = ratios[0] >= (REST_VISIBLE_LAPPED if stage == 'complete' else REST_VISIBLE) and min(ratios[1:]) >= PATH_VISIBLE
        print('CANDIDATE', stage, src.name, note, 'visible', round(rest_vis, 1), 'ratios', ratios, 'ok' if ok else 'hidden', flush=True)
        if ok and (best is None or rest_vis > best[0]): best = (rest_vis, src, comp, axis, note, ratios)
    if best is None: raise RuntimeError(f'no unoccluded piece for {stage}')
    _, src, comp, axis, note, ratios = best
    return src, comp, axis, f'{note}; visible {ratios} of its silhouette at rest and at each drop offset'


# ------------------------------------------------------------------ render passes

def render(fn):
    os.makedirs(os.path.dirname(fn), exist_ok=True)
    dt = C.render_to(fn); print('RENDERED', fn, round(dt, 1), flush=True); return dt


def mask_pass(piece, fn, samples):
    """Coverage of the piece with everything else a holdout: the house in front of it cuts it, nothing else shows."""
    sc = bpy.context.scene
    saved = (sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.use_adaptive_sampling)
    sc.cycles.samples = samples; sc.cycles.use_denoising = False; sc.cycles.use_adaptive_sampling = False
    held = []
    for o in sc.objects:
        if o.type != 'MESH' or o == piece: continue
        if o.name.startswith('shadow_catcher'):
            held.append((o, 'hide', o.hide_render)); o.hide_render = True; continue
        held.append((o, 'hold', o.is_holdout)); o.is_holdout = True
    render(fn)
    for o, kind, v in held:
        if kind == 'hide': o.hide_render = v
        else: o.is_holdout = v
    sc.cycles.samples, sc.cycles.use_denoising, sc.cycles.use_adaptive_sampling = saved


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    ap.add_argument('--stages', default=','.join(STAGES)); ap.add_argument('--variants', default='light,dark')
    ap.add_argument('--samples', type=int, default=128); ap.add_argument('--res', type=int, default=1206)
    ap.add_argument('--mask-samples', type=int, default=64)
    ap.add_argument('--drops', default=','.join(str(d) for d in DROPS))
    ap.add_argument('--skip-base', action='store_true')
    a = ap.parse_args()
    out = os.path.abspath(a.out); os.makedirs(out, exist_ok=True)
    # craft5's own parser, so every rig dial keeps its shipped default
    ns = F5.parser().parse_args(['--out', out, '--samples', str(a.samples), '--res', str(a.res)])
    T.ARGS = ns
    t0 = time.time(); F5.build(ns); print('BUILD', round(time.time() - t0, 1), flush=True)
    drops = [float(d) for d in a.drops.split(',') if d]
    for stage in a.stages.split(','):
        sdir = os.path.join(out, stage)
        src, comp, axis, note = choose(stage, drops)
        axis = Vector(axis)
        piece = sub_object(src, comp, 'timber_piece')
        old = None
        T.apply_state(C.STATES[stage], 'light', False)       # visibility only; lights are set per variant below
        src_was_hidden = src.hide_render
        if stage == 'complete':
            old = remove_faces(src, comp)                      # the board leaves its row; the piece takes its place
        pts = comp_points(piece, range(len(piece.data.polygons)))
        c = sum(pts, Vector()) / len(pts)
        rest = project(c)
        info = dict(stage=stage, source=src.name, note=note, faces=len(comp), rest_center_px=rest, res=a.res,
                    slide_axis_world=list(axis), drops=[])
        for d in drops:
            q = project(c + axis * d)
            info['drops'].append(dict(d=d, center_px=q, offset_px=(q[0] - rest[0], q[1] - rest[1])))
        bb = [project(p) for p in pts]
        info['rest_bbox_px'] = [min(p[0] for p in bb), min(p[1] for p in bb), max(p[0] for p in bb), max(p[1] for p in bb)]
        print('PIECE', json.dumps(info), flush=True)
        # geometry-only coverage masks (shared by both exposures)
        piece.hide_render = False
        mask_pass(piece, os.path.join(sdir, 'mask.png'), a.mask_samples)
        for d in drops:
            piece.location = axis * d; mask_pass(piece, os.path.join(sdir, f'mask_d{d:g}.png'), a.mask_samples)
        piece.location = (0, 0, 0)
        for v in a.variants.split(','):
            vdir = os.path.join(sdir, v)
            T.setup_lights(v)
            if stage == 'complete' and old is not None:
                src.data = old                                 # the shipped geometry for the base still
            piece.hide_render = True
            T.apply_state(C.STATES[stage], v, False)
            if not a.skip_base:
                render(os.path.join(vdir, 'base.png'))
            if stage == 'complete':
                remove_faces(src, comp)
            piece.hide_render = False
            render(os.path.join(vdir, 'with.png'))
            for d in drops:
                piece.location = axis * d; render(os.path.join(vdir, f'with_d{d:g}.png'))
            piece.location = (0, 0, 0)
            with open(os.path.join(vdir, 'piece.json'), 'w') as f: json.dump(dict(info, variant=v), f, indent=1)
        # back to the shipped house for the next stage
        if stage == 'complete' and old is not None:
            src.data = old
        bpy.data.objects.remove(piece)


if __name__ == '__main__':
    main()
