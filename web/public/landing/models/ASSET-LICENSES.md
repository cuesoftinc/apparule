# Landing scene assets

Every external asset behind the three landing scroll scenes. This is an open source project, so free licences are accepted for now; the last column marks what to replace before a commercial release.

| File | What it is | Author and source | Licence | Used by | Replace before commercial release |
| --- | --- | --- | --- | --- | --- |
| `walk.json` | One baked walk cycle from CMU subject 137, trial 38 ("sexy lady walk"), retargeted to the scene body's skeleton by `web/scripts/bake-mocap-walk.mjs` | Carnegie Mellon University Graphics Lab Motion Capture Database, http://mocap.cs.cmu.edu (files `137.asf`, `137_38.amc`) | CMU terms: free for any use, commercial included, the data may not be resold as is; credit "The data used in this project was obtained from mocap.cs.cmu.edu. The database was created with funding from NSF EIA-0196217." | `scenes/walk.ts`, `scenes/sceneRunway.ts` | no |
| `amara.glb` | The scene body: mesh, skin, eyes, brows, lashes and hair, with the skin albedo repainted at load so the base layer is charcoal | Built by the Apparule body3d pipeline from the Anny body model (NAVER Corporation, Apache-2.0, https://github.com/naver/anny) and MakeHuman system assets (CC0, https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html) | Apache-2.0 for the Anny code, CC0 for the MakeHuman hair, eyes, brows and lashes | `scenes/body.ts` | no |
| `studio.hdr` | Studio image-based lighting and reflections | Sergej Majboroda, Poly Haven "studio_small_09", https://polyhaven.com/a/studio_small_09 | CC0 1.0 | `scenes/engine.ts` | no |
| `ankara-print.webp` | The Ankara print on the dress; the two other colourways are hue rotated from it at load | Apparule repository image `ankara-cloths` (the landing page's own picture) | Owned by the project | `scenes/garment.ts` | yes, swap for a licensed or commissioned print |
| `photo-front.jpg` | Front photo traced in the body scene | Apparule repository sample photo | Owned by the project | `scenes/sceneBody.ts` | yes, a stock or consented photo |
| `photo-side.jpg` | Side photo traced in the body scene | Apparule repository sample photo | Owned by the project | `scenes/sceneBody.ts` | yes, a stock or consented photo |

Notes

- `walk.json` is a derived work: joint rotations and hip path only, no mesh.
- The runway venue, curtains and glossy floor are generated in code from primitives and need no files.
