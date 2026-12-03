# Apparule garment drafting and fitting (`api/tryon`)

Drafts garments from the vault tailor measurements (women 17, men 14; docs/flows/vault.md §2) and
places them on a person's NAVER Labs Anny body (C5; SMPL and SMPL-X are not used). Python library
and tools, no service: nothing here is deployed.

| Piece | What it does |
| --- | --- |
| `tryon/measure.py` | Reads every vault measure back from a body mesh, tape style: a girth is the convex-hull perimeter of a horizontal section, a length is a drop from the high point of the shoulder. |
| `tryon/draft.py` | Garment drafts from the measures alone: fitted mermaid dress (women), long kaftan and straight trousers (men). A draft is a list of knots (girth or ease at a drop). |
| `tryon/loft.py`, `garment.py`, `mesh.py` | Lofts each draft over the body as a closed-ring shell, adds folds where the fabric is longer than the silhouette (mermaid flare), pushes every vertex at least 0.4 cm off the skin, builds the triangle mesh. The drape is approximated from the draft, not simulated. |
| `tryon/pattern.py` | Flattens the same shell into 2D pieces with seam allowance (1.5 cm sides and top, 4 cm hem), notches, grain line, fabric length, as an SVG sheet. |
| `tryon/fit.py` | Fit read-out per zone: ease in cm (garment girth minus body girth at that height) and a label, plus a length check. |
| `tryon/materials.py`, `export.py` | Procedural Ankara print and tonal damask over CC0 ambientCG weave maps, PBR with cloth sheen; body and garments as one `.glb`. |
| `tools/render_review.py`, `render_all.py` | Blender Cycles review renders (front, side, back). |

## Run

```
make test          # numpy mannequin, needs requirements-dev.txt only
make assets        # CC0 fabric maps and HDRIs into ~/work/apparule-ml/clothes/assets, with LICENCES.md
make bodies        # six Anny bodies (needs requirements-anny.txt)
make review        # .glb, SVG pattern sheets and JSON fit read-outs for every outfit
make render        # Blender renders (needs bpy)
make test-anny     # the same checks on real Anny bodies
```

`python tools/fit_table.py --out <out> --html fit.html` turns the JSON read-outs into one page.

## Fit labels

Ease windows are common dressmaking allowances and are tunable in `fit.RULES`:
dress bust 2.5 to 10, waist 1.5 to 6, hip 3 to 12; kaftan 12 to 40 (waist and hip 45); trousers
waist 1 to 8, hip 6 to 22, thigh 6 to 22, knee 4 to 20 (thigh and knee read one leg). Below the
window is `tight`, above is `loose`. A zone is also `tight` when the draft asked for less girth
than the body allows and the cloth was held at the skin offset. Length reads `short` or `long`
beyond 1.5 cm of what the person needs.

## Limits

- Drape is a lofted approximation of how the cloth hangs, with flutes in the mermaid flare. It
  is not a cloth simulation and shows no wrinkles from movement or gravity.
- The women's template has no hip. A dress takes the hip from the body when present, else
  estimates it from the thigh (`draft.estimate_hip`).
- Large generated assets (bodies, textures, `.glb`, renders) live under `~/work/apparule-ml/`,
  not in git.

## Licences

Weave maps are ambientCG (CC0 1.0) and HDRIs are Poly Haven (CC0 1.0); `tools/fetch_assets.py`
records each download in `LICENCES.md`. The prints and skin tones are generated here.
