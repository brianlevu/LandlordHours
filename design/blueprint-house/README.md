# Blueprint house (LandlordHours 2.0 hero art)

One scripted Blender model with real construction stages. Brian approved the look on 2026-10-18.

- `blueprint_house.blend`: the model. The stage parameter controls lot → slab → framing % → roof → siding % → finished (lit windows, keys).
- `scripts/`: `house.py` builds the geometry, `render.py` renders the built and linework passes, `composite.py`, `clean_alpha.py` and `qa.py` check registration and alpha, and `save_blend.py`.
- Render: Cycles on Metal at 2048², transparent PNG. The built pass and cyan linework pass come from the same camera. In the app, draw linework BELOW the built pass.
- Python: Blender.app hung at first launch (Gatekeeper). The working route is the `bpy` 5.0.1 module in a venv (`python3 -m venv .venv && .venv/bin/pip install bpy==5.0.1`), then `.venv/bin/python scripts/render.py`.
- The full render set (about 350 MB, regenerable) lives in ~/AgentScratch/landlordhours/2026-10-18/blender/renders/. Final app assets get exported into Assets.xcassets during the build.

## WP-A production assets (2026-10-19)

The app assets in `Assets.xcassets/Blueprint/` are generated, not hand-made:

```
scripts/render_all.sh ~/AgentScratch/landlordhours/<date>/wp-a/renders        # tools, 19 house keyframes, confirm-row anim
.venv/bin/python scripts/post.py --renders <renders>/final --tool-renders <renders>/tools \
    --catalog ../../Assets.xcassets/Blueprint --masters exports --manifest exports/manifest.json
.venv/bin/python scripts/qa_wp_a.py ../../Assets.xcassets/Blueprint <qa_dir>
```

- `render.py KEYFRAMES`: k00 lot, k01 slab, k02–k11 framing 10–100%, k12 roof, k13–k17 siding 20–100%, k18 finished/lit.
  Each has a built pass (Any = light lighting, Dark = dark lighting) and a linework pass,
  same camera, 320 pt square, @2x/@3x. WP-A change: draw linework ABOVE built. A structure-mask pass cuts the built
  structure out of the linework, so the future house now shows over the lot and slab (drawn below, the lawn hid its lower storey)
  but never over built parts. Gate fix: linework is ONE flattened layer, max(0.36 x Freestyle strokes over clear faces, 0.08 x flat fill pass), so nothing stacks. Linework is an alpha-only template image tinted by the `bp_drafting` colour (Any #8FD3FF, Dark #60A8E6).
- `tools.py`: the 11 category tools, modelled in Blender with the house materials and light rig. 36 pt and 56 pt imagesets,
  Any/Dark; 1024 masters in `exports/tools/`.
- Four more tools (r4, 2026-10-19): `investing` (three brass coin stacks rising, moss growth arrow), `financing` (bronze house-shaped key on a brass ring with a terracotta tag), `insurance` (navy shield, brass rim, house emblem) and `negotiation` (a plaster and a flag-orange 3D speech bubble). They use house palette colours only. They were drawn in the sandbox (`DesignSandbox/Screens2/Screens2.xcassets/Tools/`) and ported to the app catalog `Assets.xcassets/Blueprint/Tools/`; post with `post.py --only tools --tools investing,financing,insurance,negotiation`. The new `--tools` flag posts only the named tools and keeps the other manifest entries.
- Slab readability (r4, 2026-10-19): the poured slab (k01, 100–139 h) barely differed from the bare lot because the `concrete` material was a pale plaster tone on a pale lawn. `concrete` (slab and porch deck) is now a mid stone grey (`#97938B`/`#908C84`, matte 0.92). A lighter grey around `#BDB6AA` renders almost the same lightness as the lawn under the key light, so it fails the diff check. `build_slab()` also adds `sill_plates`: timber sill plates (house `timber` material, 5 cm high, stud depth + 5 cm wide) along every wall line, stage 1. Real builds bolt them to the slab before framing, and they sit just under and proud of the framing bottom plates in every later keyframe. Measured on the 320 pt @3x built PNGs over #1E3FA6, k00→k01: before, 7.3% of pixels changed by more than 40 and warm pixels fell from 2353 to 1279 (the stake went away). After, 8.3% (light) and 8.2% (dark) changed, and warm pixels rose from 2263 to 12477, 5.5×. The ladder is at `~/AgentScratch/landlordhours/2026-10-19/house-r4/ladder.png`. Re-render with `render.py --states keyframes ...` then `post.py --only house`.
- Confirm animation: `render.py --anim --row-only` renders 13 overlay frames (30 fps, spring: slide, one overshoot, settle, exact rest) of one door-tone clapboard row (front + left walls) sliding in, with a timberInk outline and contact shadow added in post.py, with
  the rest of the house as a camera holdout, so each frame is registered to the hero canvas; draw them over the
  `k14_siding040` keyframe.
- `exports/manifest.json` lists every asset with its construction state for the house renderer (WP-H).

Polish done in WP-A: lit windows (emission 9 plus a bloom baked from a window-mask pass), lumpy clay shrubs and a fuller tree
kept inside the lot, catcher shadows limited to the lot plinth through shadow linking (no off-lot smudge), and linework
re-inked to the exact brand tokens.

Measured 2026-10-19 (`scripts/measure_size.sh`): Blueprint adds 8.5 MB to the universal Assets.car, 5.5 MB to an iPhone @3x
thinned download and 2.9 MB to an iPad @2x one (after the gate fixes). Render times on the Mini (Metal): built 40 s, linework 36 s, mask 19 s per
keyframe at 1920; tools 6 s each at 1024; confirm-row frames 12 s at 1440; about 65 min for the whole set.

## Craft direction, pass 3: dusk / night and windows that show state (2026-10-24)

The `proto/dir-craft` art (`Assets.xcassets/Craft/`, `Sources/Resources/Craft/craft_build_*.mov`) is generated by:

- `craft.py`: the lot block, camera, stages and the 39-piece drop.
- `craft2.py`: detail and CC0 materials. The textures and HDRI are not committed (296 MB). Fetch them with `fetch_ph.py`, or point `LH_CC0_DIR` at a copy.
- `craft3.py`: the lighting and palette pass. There is one rig: light mode is DUSK and dark mode is NIGHT. `--lit on,off` renders the lit state (`craft_<stage>`) and the dark-window state (`craft_<stage>-unlit`). The rig dials are command-line flags, and their defaults are the shipped values.
- `craft_post.py`, then `craft3_post.py`: soft edge fades for the alpha. `install_craft3.py` copies the renders into the catalog. `sheets3.py` and `measure3.py` make the comparison sheets and repeat the art-direction verdict's measurements.

```
cd design/blueprint-house/scripts; OUT=~/AgentScratch/landlordhours/<date>/dir-craft3
../../../.venv/bin/python craft3.py --states started,frame70,framing,half,complete --variants light,dark --lit on,off --out $OUT/renders/stills   # ~20 s/still, 128 spp
../../../.venv/bin/python craft3.py --anim --variants light,dark --samples 64 --out $OUT/renders/anim                                         # ~16 s/frame, 120 frames
python3 craft_post.py $OUT/renders/stills/*.png $OUT/renders/anim/build_*/f_*.png && python3 craft3_post.py $OUT/renders/stills/*.png $OUT/renders/anim/build_*/f_*.png
ffmpeg -framerate 30 -i $OUT/renders/anim/build_light/f_%03d.png -c:v hevc_videotoolbox -alpha_quality 0.9 -tag:v hvc1 -pix_fmt bgra -b:v 12M $OUT/renders/anim/craft_build_light.mov   # same for dark
python3 install_craft3.py --stills $OUT/renders/stills --clips $OUT/renders/anim --repo ../../..
```
The Python is the bpy 5.0.1 venv (any venv with `bpy==5.0.1` works, for example `~/tmp/lh-craft/.venv`). Run it headless. The Blender.app cask is broken on the Mini.

## Craft direction, pass 5: the sculpt pass (2026-10-24, branch `art/house-sculpt`, not yet in the catalog)

Same rig, palette, stages, drop and camera as pass 3/4; only the forms change. `craft5.py` runs on top of `craft3.py`:

- Soft forms on one radius ladder (`RADII` in `craft5.py`): fine 0.014, medium 0.03, large 0.05, round 3–4-segment bevels with hardened normals. Rounded lot block (0.28 plan corners, 0.06 lawn rim).
- Roof: overhang 0.45 (was 0.35), 0.07 tiles, thick verge boards and fascia, a 0.045 ridge sag. Chunkier casings, sills, sashes, door casing, porch posts and beam; a softer one-pot chimney.
- Geometry knobs live in `house.py` `KN` (defaults reproduce pass 1–4 exactly); `craft5.py` `SCULPT` sets the pass-5 values.
- The camera is pinned to pass 3 (`scripts/camera_pin.json`, dumped with `craft5.py --no-sculpt --dump-camera`), so the bigger overhang does not reframe the art.
- §F.1 slots: `SLOTS` in `craft5.py` (roof = tile + ridge, siding = plaster, trim, door). Materials are renamed `LH_slot_<slot>` and tagged `lh_slot`. `--neutral` renders them at linear 0.5 grey; `--masks half,complete` writes `craft_slots_<stage>.png` (R roof, G siding, B trim, A door).
- `craft_house.blend` is the pass-5 scene (last state rendered; textures are external, see `fetch_ph.py`).

```
cd design/blueprint-house/scripts; OUT=~/AgentScratch/landlordhours/<date>/dir-craft5; PY=~/tmp/lh-craft/.venv/bin/python
$PY craft5.py --states started,frame70,framing,half,complete --variants light,dark --lit on,off --out $OUT/renders/stills   # ~21 s/still
$PY craft5.py --anim --variants light,dark --samples 64 --out $OUT/renders/anim                                        # ~23 s/frame
$PY craft5.py --masks half,complete --out $OUT/renders/masks
python3 craft_post.py $OUT/renders/stills/*.png $OUT/renders/anim/build_*/f_*.png && python3 craft3_post.py $OUT/renders/stills/*.png $OUT/renders/anim/build_*/f_*.png
python3 sheets5.py compare --before <pass-3 stills> --after $OUT/renders/stills --out $OUT/compare.jpg
python3 measure3.py --probes <probes.json> --light ... --dark ...;  python3 measure_night.py $OUT/renders/stills/*_dark.png
```
Clips and install are the same as pass 3 (`ffmpeg ... hevc_videotoolbox`, `install_craft3.py`).

## Log time small win: one timber piece (2026-12-12)

Brian decided on 2026-12-12 that the Log time "small win" builds ONE timber piece into the house. The piece is an added
layer over the shipped `craft_<stage>-unlit` stills; the stills themselves do not change.

- `timber_piece.py` runs on top of `craft5.py` (the shipped sculpt pass: same build, pinned camera, rig and palette). Per
  stage it picks the next thing the build would add on a camera-facing wall and copies that one box from the house's own
  object (same material, UVs, bevel, light links): started and frame70 a stud of an upcoming framing bay, framing the
  camera-side rafter on the front gable wall (`rafter_m01`), half the longest camera-facing board of the next siding row,
  complete one existing left-wall siding board that re-settles into its own slot. It renders the base still, the still
  with the piece, the piece lifted 0.9, 0.4 and 0.12 m (the drop frames), and holdout coverage masks.
- `timber_piece_post.py` applies the shipped edge post (`craft_post.py`, `craft3_post.py`), checks each base render
  against the lossless master (`repro_check.py`; the masters are the PNGs in commit 348ea141, before the HEIC
  conversion), writes two layers per stage and exposure, measures registration and the drop, and draws the contact sheet.
  - `craft_piece_<stage>`: the piece (rgb from the full render, alpha = its holdout-cut coverage).
  - `craft_piece_<stage>-shadow`: what the piece changes around itself (contact shadow, bounce), never the piece.
  Both are full 1206² canvases in the still's own frame (3x, light = dusk, dark = night), so they register by
  construction. PNG, not HEIC, so the alpha edges stay exact.

```
cd design/blueprint-house/scripts; OUT=~/AgentScratch/landlordhours/<date>/timber-piece
uv venv --python 3.11 $OUT/.venv && uv pip install --python $OUT/.venv/bin/python bpy==5.0.1 pillow
export LH_CC0_DIR=$OUT/cc0   # then fetch_ph.py: tex rough_wood, plywood, worn_rock_natural_01, red_brick_03, leafy_grass,
                             # brown_mud_rocks_01, excavated_soil_wall (1k); hdri kloofendal_48d_partly_cloudy_puresky (2k)
mkdir -p $OUT/ref && for n in started frame70 framing half complete; do for v in light dark; do git show 348ea141:Assets.xcassets/Craft/craft_$n-unlit.imageset/craft_$n-unlit_$v.png > $OUT/ref/craft_$n-unlit_$v.png; done; done
$OUT/.venv/bin/python timber_piece.py --out $OUT/renders                     # ~70 renders, ~25 s each on the Mini (Metal)
$OUT/.venv/bin/python timber_piece_post.py --renders $OUT/renders --ref $OUT/ref --catalog ../../../Assets.xcassets/Craft --qa $OUT
```
The first render in a fresh venv spends about 3.5 minutes compiling the Metal kernels. `timber_piece_post.py` exits 1 if
any base render drifts from the shipped master (any alpha shift, or a mean difference over 0.05 levels).

### Round 2 (2026-12-12): pieces that read in motion at the card

Measured in the app at the 132 pt card, the round-1 boards did not show in motion (half, complete), and the stud and
joist were faint. Round 2 (`pick2()` in `timber_piece.py`, the default; `--round1` gives the old picks):
- every piece drops from above, its travel set to 12 pt at the card (`TRAVEL_PT`);
- started: the same rim joist;
- frame70: the most visible whole unbuilt upper-storey wall section;
- half: the next whole siding course round the house;
- complete: the porch roof panel (ply and slate of `porch`). `LH_COMPLETE_PIECE=door` tries the front door, which
  fails at night.
- framing keeps the round-1 rafter; it is the bar.

complete's piece already exists in the still, so the post also writes `craft_piece_complete-gap` (the house with the
roof away) and `craft_piece_complete-cut` (alpha-only, to erase with `.destinationOut` where the roof stands against the
clear canvas). `motion_check.py` composes the card house at rest and at 30% of the travel, in light and night, and
reports the changed-pixel share against framing (acceptance ≥ 0.5x):

```
$OUT/.venv/bin/python motion_check.py --catalog ../../../Assets.xcassets/Craft --ref $OUT/ref --pieces $OUT/renders \
    --out $OUT/motion --json $OUT/motion.json --contact $OUT/contact.png
```

The sub-object now takes the house's current materials (`H.MATS` by the source's `mats` names). Before, a piece cut
from an object that `apply_state` had not yet visited kept `house.py`'s original material, so the porch slate rendered
grey.
