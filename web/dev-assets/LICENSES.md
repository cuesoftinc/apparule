# Dev-only viewer assets

Served by the dev-only route `/dev/body-viewer` (see `next.config.ts`); never in `public/`, never in the production image.

| File | Source | Licence |
| --- | --- | --- |
| `sample.glb` | Exported by `api/segmentation/body3d` from the Anny body model (NAVER Labs, Apache-2.0 code, CC0 assets). Skin, strand-grown hair and underwear are procedural; brows, lashes and eye proxies are MakeHuman system assets. | CC0 1.0 |
| `studio.hdr` | Poly Haven "Studio Small 09" by Sergej Majboroda, 1k, https://polyhaven.com/a/studio_small_09 | CC0 1.0 |

Regenerate the sample: `make body3d-export PRESET=amara RINGS=--rings TEXTURE=1024 OUT=$PWD/web/dev-assets/sample.glb`.
