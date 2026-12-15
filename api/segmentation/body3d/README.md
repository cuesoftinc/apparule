# body3d

Exports an Anny body (NAVER Labs, ruling C5) as a glTF 2.0 binary: metric scale, standard A-pose, UVs, normals, tangents, PBR materials, optional measurement rings. The web viewer (`web/src/components/body-viewer`) and the Flutter viewer (`mobile/flutter/lib/src/core/ui/body_viewer.dart`) show the same `.glb`.

## Use

```
make body3d-assets                       # one-off: CC0 assets into $APPARULE_BODY3D_ASSETS
make body3d-export PRESET=amara RINGS=--rings OUT=$PWD/amara.glb
make body3d-export PRESET=tom PARAMS=$PWD/body.json OUT=$PWD/custom.glb   # BodyParams fields over a preset
make body3d-review OUT=$HOME/review      # bake occlusion, then Cycles renders (front, side, back, face, eyes, three-quarter, profile) of the four review bodies
make verify-body3d                       # real-Anny tests, no skips
```

`python -m body3d export --params '{"weight": 0.7, "skin_tone": "deep"}'` (or `--params body.json`) lays any `BodyParams` fields over the chosen preset. `BodyParams` (`params.py`) holds Anny's phenotype values (gender, age, height, weight, muscle, proportions, race weights) plus the look: `skin_tone` (eight tones, `very_light` to `ebony`), hair (a style id; a hijab or head wrap takes a fabric in `hair_colour`), brows, lashes, eye colour, freckles, `clothing` colour (`grey`, `ivory`, `charcoal`, `black`, `navy`, `sage`, `terracotta`, `dusty_rose`), `face` (Anny local changes, 254 labels in -1 to 1, so each person has their own nose, jaw, cheekbones and lids) and `expression` (Anny facial actions, 0 to 1; the presets use a relaxed mouth and a small brow lift). Six presets: `amara`, `chidi`, `mei`, `tom`, `chosen` (the one chosen model every sample, demo and landing scene shows: the Live tile woman, short cropped black hair, deep brown skin) and `chosen_man` (the male model beside her on the landing).

Frame: +Y up, +Z front, metres. Anny is Z up and front -Y, so `(x, y, z)` becomes `(x, z, -y)`. The `height` parameter is not linear in stature; `solve_height_param` bisects to the requested `--height-cm`.

Measurement rings (`rings.py`) are tape girths: the mesh is cut by a plane and the girth is the perimeter of the cut's convex hull, because a taut tape bridges hollows (gluteal cleft, the gap between the thighs, the navel). Torso and leg planes are horizontal, arm planes are perpendicular to the bone.

| Ring | Where |
| --- | --- |
| Chest (bust) | the fullest tape girth within 3 cm of the bust level, the height where the torso protrudes furthest to the front, below the armpits |
| Waist | the narrowest tape girth between the seat and 3% of stature under the bust |
| Hip | the fullest seat girth: the largest tape girth from 2 cm above the crotch up to the waist |
| Neck, ankle | the smallest tape girth in their span |
| Thigh, knee, calf | 5 cm below the crotch, at the knee joint, the largest below the knee |
| Upper arm, wrist | halfway down the upper arm, four fifths down the forearm |

The three torso rings are drawn where the body is dressed: `worn_ring` takes the taut hull of the cut through the tee or shorts at the ring's height, so the band lies on the cloth a person sees (the measured circumference stays the skin's). Each level is found on the mesh, never taken from a template height, so a ring sits at the bust, waist and seat of any body.

`render_blender.py` also writes `<prefix>_<view>.json` beside each render of a body with rings: where each ring meets the body's outline in the picture (its right-most visible point, as shares of the picture from its top left). The Your Body screen starts each leader line there and the landing phone stills draw theirs from it (`web/scripts/landing-phone-body/compose.py`), so a callout ends on its ring.

A raw cut contour reads more than a tape: at 2 cm above the crotch it follows the gap between the thighs and the gluteal cleft, which adds 4 to 9 cm (amara 112.7 against the tape's 103.5, tom 112.0 against 107.8). The tape girth is what a tailor records, so the hip ring uses it.

Each ring node is `ring_<name>` with `extras {measure, label, circumference_cm}`; the same figures sit in `info["measurements"]`.

## How the body is made

Everything is procedural from the body geometry, so it fits any shape and any tone.

Skin (`skin_model.py`, `textures.py`):

- albedo from a melanin and blood model: dermis colour, absorbed by melanin per tone, reddened by blood where vessels sit near the surface (cheeks, nose, ears, lips, knuckles, knees, nail beds), darker at creases, joints and under the eyes, lighter on palms and soles, a darker scalp under short hair
- pores as cellular (Worley) pits sampled at world positions, so detail has one physical scale and no UV seams, plus fine wrinkles and a tangent-space normal map
- occlusion, roughness, metal in one ORM image: cavity occlusion, replaced by a real ambient occlusion bake (`tools/bake_ao.py`, Cycles on the CPU, body, clothes and eyes occluding each other) when `--ao` is given, as `tools/review.sh` does, sebum-shiny T-zone, matte elsewhere
- `KHR_materials_sheen` (the soft edge), `KHR_materials_clearcoat` (faint), `KHR_materials_ior`; the Blender renders add random-walk subsurface scattering at real depths

Hair (`hair.py`, `hair_shells.py`): fourteen customer-facing styles (`afro`, `twists`, `locs`, `braids`, `low_cut`, `fade`, `bald`, `straight`, `wavy`, `bob`, `side_part`, `crop`, plus the cloth `hijab` and `head_wrap` of `headwear.py`; the presets keep the old names `afro01`, `short02`, `bob01`, `short01`) grown as up to 80 000 strands that collide with the scalp, with coils, clumps, flyaway strands and a softened hairline (a bob keeps clear of the eyes, a crop fades into the skin at the sides). The `.glb` carries shell layers (offset copies of the scalp surface on one grid over azimuth and elevation, with the strand texture in the tone only; a smooth coverage field is the vertex alpha, so an edge is a contour and never a staircase; layers sink onto the scalp at the hairline and roll into the lining at a hem, so no edge opens onto a dark void; compact uint8 colours); `--hair-npz` also writes the strands, which the Blender renders turn into hair curves with the Principled Hair BSDF.

Vellus (`vellus.py`): 260 000 pale fuzz strands over the whole body (thinner on palms, absent on lips, nails and lids) and, on men, darker longer hair on legs, forearms, chest and abdomen. Written into the hair npz and rendered as 3-point curves, so rim light catches them. They are not in the `.glb`.

Clothes (`garments.py`): the body surface clipped along smooth lines, lifted off the skin (the tee 7.5 mm, the shorts 4.5 mm, both bridging hollows by up to a centimetre), with a tileable jersey tile tinted to the chosen colour (albedo, normal, ORM), a darker hem in the vertex colour and `KHR_materials_sheen`. Every body wears a fitted crew-neck t-shirt with short sleeves and mid-thigh shorts (a shade deeper than the tee); head, hands, forearms, shins and feet stay bare. The Cycles renders weld the pieces and give them thickness.

Eyebrows, eyelashes and eyes are MakeHuman proxy meshes fitted with their `.mhclo` files (`proxies.py`). The Blender renders replace the eyes with a modelled eye: refractive cornea, iris fibres, limbal ring, scleral vessels.

Renders (`tools/pr_scene.py`, `tools/pr_materials.py`, `tools/render_blender.py`): Cycles, a CC0 studio HDRI plus key, fill and rim lights, a seamless backdrop, 85 mm with mild depth of field, AgX, OpenImageDenoise, then a little film grain and vignette. Skin is a Principled BSDF with random-walk subsurface, per-person melanin and blood variation from the baked maps, roughness variation and a faint sebum coat; eyes have a Fresnel-glossy cornea, iris fibres and a wet line. `BODY3D_DEVICE=cpu` forces the CPU when the GPU runs out of memory.

## Characters F1 and M1

`--preset f1` and `--preset m1` (or `BodyParams.character = "F1" | "M1"`) put a sculpted, photo-textured head on any measurement-driven body (R154, R155). Only the head is the character: the body keeps its shape from the measurements, and the head is scaled by the body's own head frame, so two bodies of different build carry the same face.

How a character is made (once per character, from its three reference photos; outputs live in `characters/<id>/`):

1. `tools/character_lms.py` finds face landmarks (478) and body-part masks in the photos and in a flat render of the stock head (needs `mediapipe`, run in its own venv).
2. `tools/character_fit.py fit` takes the stock head's landmarks as the correspondence and moves the head (refined one level in the face region by `refine.py`) onto the photos: x and y from the front photo, depth from the front and three-quarter photos, the profile from the side silhouette; smooth, with the neck left alone.
3. `tools/character_bake.py` projects the photos into the head's own cylinder UV (`headuv.py`, 4096 by 2048): z-buffer visibility, lighting flattened, five views blended band by band, the neck and anything unseen filled from the body's procedural skin scaled to the photo's tone. Image maths runs on the GPU (torch, mps). Loading a character lifts every skin texel to at least 0.6 of the median luminance round it (`textures.lift_dark_speckles`, hair left alone): the bake's detail boost turns single stubble hairs and pores into near-black texels that read as speckles in the viewers.
4. `tools/character_hair.py` carves the outer surface of the hair from the photo silhouettes; `haircards.py` lays curved cards between the skull and that surface at export.

The glb carries the head as its own primitive (`skin_head` material) next to the body's; the exporter writes no skeleton, so nothing needs re-attaching at the neck. `tests_body3d/test_character.py` covers it.

## Asset sources and licences

The full table, hair set included, is `ASSET-LICENSES.md`.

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
| `hair.py`, `hair_shells.py`, `vellus.py` | strand hair styles, the shell layers for the `.glb`, body fuzz and hair for the renders |
| `garments.py` | clipped t-shirt and shorts meshes and the knit tile |
| `rings.py` | ring measurement and ribbon meshes |
| `gltf.py` | minimal glTF 2.0 writer and reader |
| `export.py`, `__main__.py` | the `.glb` export and CLI |
| `tools/capture_guide.py` | frames a body in the Body Capture viewfinder (`render_blender.py --camera-x --camera-z --distance`), renders the sample photo, traces the body's silhouette a constant gap outside it into the dashed guide, and writes the paths the app and the web draw |
| `tools/render_blender.py`, `tools/pr_scene.py`, `tools/pr_materials.py`, `tools/bake_ao.py`, `tools/review.sh` | Cycles renders for review pictures (needs `pip install bpy`, Python 3.13) |

## Tests

- `api/segmentation/tests/test_body3d_pure.py` (numpy only, part of `make verify-segmentation`): glTF writer, ring slicing, proxy fitting, parameters, melanin model, asset pins
- `api/segmentation/tests_body3d` (`make verify-body3d`, needs `requirements-body3d.txt` and the assets; CI runs it when the exporter changes): stature within 1 cm at metric scale, A-pose angle, UV range, unit normals, tangents, PBR material set, normal map statistics, rings against measurements, the hip ring against an independent tape scan of the exported mesh, the waist against the narrowest independent tape scan between seat and bust, skin-tone luminance range, UV baking and noise, per-person faces, vellus, hair shells, welded clothes that cover the trunk and thighs only, baked occlusion

## Not done

- Web asset size: the dev sample (amara, 1024 px textures, rings, baked occlusion) is 5.2 MB. Hair is 2.3 MB of it.
- The web viewer reads `extras.apparule.skin_luminance` and the colour scheme: in Dark, deep skin stands in a lit backdrop (the text token fading into the card) and lighter skin gets a rim light and a lit patch of floor; pale skin on the white Light card stays under 3:1 against it.
- Not yet mistaken for a photograph. The renders read as high-end CG: faces come from Anny's phenotype and local changes with no scanned or sculpted detail, skin has pores, tone variation and vellus but no real subsurface in the viewers, and brows and lashes are still alpha cards.
- The `.glb` hair is shell layers, not strands, so web and phone show less hair detail than the Cycles strand render, and the strand fuzz and flyaways exist only in the renders.
- The hip is the fullest tape girth between the crotch and the waist; a tailor's seat girth that wraps both thighs below the crotch is larger (amara 112.6 cm against 103.5 cm here).
- The pose is fixed (A-pose). Clothes beyond the t-shirt and shorts need a rig-driven pose or garment simulation on top.
