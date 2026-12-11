# Landing scene assets

Every external asset behind the three landing scroll scenes. This is an open source project, so free licences are accepted for now; the last column marks what to replace before a commercial release.

| File | What it is | Author and source | Licence | Used by | Replace before commercial release |
| --- | --- | --- | --- | --- | --- |
| `chosen.glb` | The scene body, the one chosen model (the Live tile woman: short cropped hair, deep brown skin): mesh, skin, fitted t-shirt and shorts, eyes, brows, lashes and hair | Built by the Apparule body3d pipeline from the Anny body model (NAVER Corporation, Apache-2.0, https://github.com/naver/anny) and MakeHuman system assets (CC0, https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html) | Apache-2.0 for the Anny code, CC0 for the MakeHuman hair, eyes, brows and lashes | `scenes/body.ts` | no |
| `studio.hdr` | Studio image-based lighting and reflections | Sergej Majboroda, Poly Haven "studio_small_09", https://polyhaven.com/a/studio_small_09 | CC0 1.0 | `scenes/engine.ts` | no |
| `ankara-print.webp` | The blue and orange Ankara fan print on the dress; the two other colourways are hue rotated from it at load | Drawn procedurally by `web/scripts/ankara-print/make_print.py` | Owned by the project | `scenes/garment.ts` | yes, swap for a licensed or commissioned print |
| `photo-front.jpg` | Front photo traced in the body scene | Apparule repository sample photo | Owned by the project | `scenes/sceneBody.ts` | yes, a stock or consented photo |
| `photo-side.jpg` | Side photo traced in the body scene | Apparule repository sample photo | Owned by the project | `scenes/sceneBody.ts` | yes, a stock or consented photo |

Notes

- The runway venue, curtains and glossy floor are generated in code from primitives and need no files.
