# body3d

Exports an Anny body (NAVER Labs, ruling C5) as a glTF 2.0 binary: metric scale, standard A-pose, UVs, normals, tangents, PBR materials, optional measurement rings. The web viewer (`web/src/components/body-viewer`) and the Flutter viewer (`mobile/flutter/lib/src/core/ui/body_viewer.dart`) show the same `.glb`.

## Use

```
make body3d-assets                       # one-off: CC0 assets into $APPARULE_BODY3D_ASSETS
make body3d-export PRESET=amara RINGS=--rings OUT=$PWD/amara.glb
make body3d-review OUT=$HOME/review      # Blender Cycles renders of the four review bodies
make verify-body3d                       # real-Anny tests, no skips
```

`BodyParams` (`params.py`) holds Anny's phenotype values (gender, age, height, weight, muscle, proportions, race weights) plus the look: `skin_tone` (eight tones, `very_light` to `ebony`), hair, brows, lashes, eye colour, freckles. Four presets: `amara`, `chidi`, `mei`, `tom`.

Frame: +Y up, +Z front, metres. Anny is Z up and front -Y, so `(x, y, z)` becomes `(x, z, -y)`. The `height` parameter is not linear in stature; `solve_height_param` bisects to the requested `--height-cm`.

Measurement rings (`rings.py`) slice the mesh at landmarks taken from the rig (neck, chest, waist, hip, thigh, knee, calf, ankle, upper arm, wrist). Each ring node is `ring_<name>` with `extras {measure, label, circumference_cm}`; the same figures sit in `info["measurements"]`.

## How the skin is made

Skin is procedural, from the body geometry, so it fits any shape and any tone (`textures.py`):

- albedo: the chosen tone, region variation (cheeks, nose, knuckles, elbows and knees darker, palms and soles lighter), mottling, optional freckles; lips, eyelids and nails from the CC0 MPFB2 masks Anny ships
- occlusion, roughness, metal in one ORM image: cavity occlusion, sebum-shiny T-zone, matte elsewhere
- tangent-space normal map from a pore height field sampled at world positions (3D noise), so detail has one physical scale and no UV seams
- `KHR_materials_sheen` (warm, tone-matched, the subsurface-like soft edge), `KHR_materials_clearcoat` (faint), `KHR_materials_ior`
- a painted base layer (briefs; a bandeau top on female bodies) so fitting previews are not nude

Hair, eyebrows, eyelashes and eyes are MakeHuman proxy meshes fitted to the Anny body with their `.mhclo` files (`proxies.py`), recoloured per hair colour. Hair is alpha-masked cards; eyebrows and lashes are alpha-blended; the eye cornea shell is dropped and the eyeball carries a clearcoat.

## Asset sources and licences

| Asset | Source | Licence |
| --- | --- | --- |
| Body mesh, blend shapes, rig | Anny, https://github.com/naver/anny (code), MPFB2 / MakeHuman base mesh (assets) | code Apache-2.0, assets CC0 1.0 |
| Lip, ear, eyelid, nail masks | MPFB2 textures shipped with Anny | CC0 1.0 |
| Hair, eyebrows, eyelashes, eyes | MakeHuman system assets, https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html | CC0 1.0 |
| Studio lighting HDRI | Poly Haven "Studio Small 09" by Sergej Majboroda, https://polyhaven.com/a/studio_small_09 | CC0 1.0 |
| Skin maps, rings, glTF writer, viewers | this repository | repository licence |

`python -m body3d.fetch_assets` downloads the MakeHuman pack and the HDRI and writes `LICENSES.json` beside them, one entry per file with source and licence. Every exported `.glb` carries the same table in `extras.apparule.licences`. The MakeHuman skins (nude photographic textures) are deliberately not used.

## Layout

| File | Role |
| --- | --- |
| `params.py` | parameters, skin tones, presets |
| `body.py` | Anny geometry, stature solve, normals, tangents |
| `proxies.py` | MakeHuman proxy parsing and fitting |
| `uvbake.py`, `noise.py`, `textures.py` | UV-space baking and the skin maps |
| `rings.py` | ring measurement and ribbon meshes |
| `gltf.py` | minimal glTF 2.0 writer and reader |
| `export.py`, `__main__.py` | the `.glb` export and CLI |
| `tools/render_blender.py`, `tools/review.sh` | Cycles renders for review pictures (needs `pip install bpy`, Python 3.13) |

## Tests

- `api/segmentation/tests/test_body3d_pure.py` (numpy only, part of `make verify-segmentation`): glTF writer, ring slicing, proxy fitting, parameters
- `api/segmentation/tests_body3d` (`make verify-body3d`, needs `requirements-body3d.txt` and the assets): stature within 1 cm at metric scale, A-pose angle, UV range, unit normals, tangents, PBR material set, normal map statistics, rings against measurements, skin-tone luminance range, UV baking and noise

## Not done

- Not photographic: it reads as a good real-time or offline CG figure, not a photograph. Hair cards show their grid at close range; the face has no per-person detail.
- Skin has no true subsurface scattering in glTF; the viewers fake it with sheen, Blender renders add it.
- The pose is fixed (A-pose). Clothes need a rig-driven pose or garment simulation on top.
