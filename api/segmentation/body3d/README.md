# body3d

Exports an Anny body (NAVER Labs, ruling C5) as a glTF 2.0 binary: metric scale, standard A-pose, UVs, normals, tangents, PBR materials, optional measurement rings. The web viewer (`web/src/components/body-viewer`) and the Flutter viewer (`mobile/flutter/lib/src/core/ui/body_viewer.dart`) show the same `.glb`.

## Use

```
make body3d-assets                       # one-off: CC0 assets into $APPARULE_BODY3D_ASSETS
make body3d-export PRESET=amara RINGS=--rings OUT=$PWD/amara.glb
make body3d-export PRESET=tom PARAMS=$PWD/body.json OUT=$PWD/custom.glb   # BodyParams fields over a preset
make body3d-review OUT=$HOME/review      # Blender Cycles renders (front, side, back, face) of the four review bodies
make verify-body3d                       # real-Anny tests, no skips
```

`python -m body3d export --params '{"weight": 0.7, "skin_tone": "deep"}'` (or `--params body.json`) lays any `BodyParams` fields over the chosen preset. `BodyParams` (`params.py`) holds Anny's phenotype values (gender, age, height, weight, muscle, proportions, race weights) plus the look: `skin_tone` (eight tones, `very_light` to `ebony`), hair, brows, lashes, eye colour, freckles. Four presets: `amara`, `chidi`, `mei`, `tom`.

Frame: +Y up, +Z front, metres. Anny is Z up and front -Y, so `(x, y, z)` becomes `(x, z, -y)`. The `height` parameter is not linear in stature; `solve_height_param` bisects to the requested `--height-cm`.

Measurement rings (`rings.py`) are tape girths: the mesh is cut by a plane and the girth is the perimeter of the cut's convex hull, because a taut tape bridges hollows (gluteal cleft, the gap between the thighs, the navel). Torso and leg planes are horizontal, arm planes are perpendicular to the bone.

| Ring | Where |
| --- | --- |
| Hip | the fullest seat girth: the largest tape girth from 2 cm above the crotch up to the waist |
| Waist | Anny's own waist loop (46 base-mesh vertices), so `waist_cm` equals Anny's `waist_circumference` |
| Chest | the largest tape girth below the armpits |
| Neck, ankle | the smallest tape girth in their span |
| Thigh, knee, calf | 5 cm below the crotch, at the knee joint, the largest below the knee |
| Upper arm, wrist | halfway down the upper arm, four fifths down the forearm |

A raw cut contour reads more than a tape: at 2 cm above the crotch it follows the gap between the thighs and the gluteal cleft, which adds 4 to 9 cm (amara 112.7 against the tape's 103.5, tom 112.0 against 107.8). The tape girth is what a tailor records, so the hip ring uses it.

Each ring node is `ring_<name>` with `extras {measure, label, circumference_cm}`; the same figures sit in `info["measurements"]`.

## How the body is made

Everything is procedural from the body geometry, so it fits any shape and any tone.

Skin (`skin_model.py`, `textures.py`):

- albedo from a melanin and blood model: dermis colour, absorbed by melanin per tone, reddened by blood where vessels sit near the surface (cheeks, nose, ears, lips, knuckles, knees, nail beds), darker at creases, joints and under the eyes, lighter on palms and soles, a darker scalp under short hair
- pores as cellular (Worley) pits sampled at world positions, so detail has one physical scale and no UV seams, plus fine wrinkles and a tangent-space normal map
- occlusion, roughness, metal in one ORM image: cavity occlusion (optionally a Cycles bake), sebum-shiny T-zone, matte elsewhere
- `KHR_materials_sheen` (the soft edge), `KHR_materials_clearcoat` (faint), `KHR_materials_ior`; the Blender renders add random-walk subsurface scattering at real depths

Hair (`hair.py`, `hair_cards.py`): four styles (`afro01`, `short02` crop, `bob01`, `short01` side part) grown as 46 000 to 70 000 strands that collide with the scalp, with coils, clumps and a softened hairline. The `.glb` carries ribbon cards textured with a procedural fibre atlas; `--hair-npz` also writes the strands, which the Blender renders turn into hair curves with the Principled Hair BSDF.

Underwear (`garments.py`): the body surface clipped along smooth lines, lifted off the skin, with a tileable knit tile (albedo, normal, ORM) and `KHR_materials_sheen`. Briefs for everyone (high cut on female bodies, trunks on male bodies) and a bandeau on female bodies.

Eyebrows, eyelashes and eyes are MakeHuman proxy meshes fitted with their `.mhclo` files (`proxies.py`). The Blender renders replace the eyes with a modelled eye: refractive cornea, iris fibres, limbal ring, scleral vessels.

Renders (`tools/pr_scene.py`, `tools/pr_materials.py`, `tools/render_blender.py`): Cycles, a CC0 studio HDRI plus key, fill and rim lights, a seamless backdrop, 85 mm with mild depth of field, AgX, OpenImageDenoise.

## Asset sources and licences

| Asset | Source | Licence |
| --- | --- | --- |
| Body mesh, blend shapes, rig | Anny, https://github.com/naver/anny (code), MPFB2 / MakeHuman base mesh (assets) | code Apache-2.0, assets CC0 1.0 |
| Lip, ear, eyelid, nail masks | MPFB2 textures shipped with Anny | CC0 1.0 |
| Eyebrows, eyelashes, eye proxies | MakeHuman system assets, https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html | CC0 1.0 |
| Studio lighting HDRI | Poly Haven "Studio Small 09" by Sergej Majboroda, https://polyhaven.com/a/studio_small_09 | CC0 1.0 |
| Skin maps, strand hair, garments, rings, glTF writer, viewers | this repository | repository licence |

`python -m body3d.fetch_assets` downloads the MakeHuman pack and the HDRI and writes `LICENSES.json` beside them, one entry per file with source and licence. Every exported `.glb` carries the same table in `extras.apparule.licences`. The MakeHuman skins (nude photographic textures) are deliberately not used.

## Layout

| File | Role |
| --- | --- |
| `params.py` | parameters, skin tones, presets |
| `body.py` | Anny geometry, stature solve, normals, tangents |
| `proxies.py` | MakeHuman proxy parsing and fitting |
| `uvbake.py`, `noise.py`, `skin_model.py`, `textures.py` | UV-space baking, melanin skin model and the skin maps |
| `hair.py`, `hair_cards.py` | strand hair styles and the ribbon cards for the `.glb` |
| `garments.py` | clipped underwear meshes and the knit tile |
| `rings.py` | ring measurement and ribbon meshes |
| `gltf.py` | minimal glTF 2.0 writer and reader |
| `export.py`, `__main__.py` | the `.glb` export and CLI |
| `tools/render_blender.py`, `tools/pr_scene.py`, `tools/pr_materials.py`, `tools/review.sh` | Cycles renders for review pictures (needs `pip install bpy`, Python 3.13) |

## Tests

- `api/segmentation/tests/test_body3d_pure.py` and `test_body3d_photoreal.py` (numpy only, part of `make verify-segmentation`): glTF writer, ring slicing, proxy fitting, parameters, melanin model, cellular noise, garment clipping, knit and fibre textures
- `api/segmentation/tests_body3d` (`make verify-body3d`, needs `requirements-body3d.txt` and the assets; CI runs it when the exporter changes): stature within 1 cm at metric scale, A-pose angle, UV range, unit normals, tangents, PBR material set, normal map statistics, rings against measurements, the hip ring against an independent tape scan of the exported mesh, the waist against Anny's waist circumference, skin-tone luminance range, UV baking and noise

## Not done

- Web asset size: a `.glb` at 2048 px textures is 4.2 MB (chidi), 4.5 MB (tom), 6.3 MB (mei), 6.8 MB (amara); the dev sample (amara, 1024 px, with rings) is 5.8 MB. Hair cards are 1.8 MB of it.
- Not yet mistaken for a photograph. The renders read as high-end CG: faces come from Anny's phenotype with no per-person sculpting, skin has pores and tone variation but no fine vellus hair or sweat sheen, hair has no flyaway strands, and brows and lashes are still alpha cards.
- The `.glb` hair is ribbon cards, so web and phone show less hair detail than the Cycles strand render.
- The pose is fixed (A-pose). Clothes beyond underwear need a rig-driven pose or garment simulation on top.
