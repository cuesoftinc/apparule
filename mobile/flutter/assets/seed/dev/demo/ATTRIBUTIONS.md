# Demo fixtures

`body-render-*.jpg` and `try-on-render.jpg` are the fixtures of the body viewer and try-on screens
(mobile-implementation.md §6). People, looks and post photographs are in `social/`.

## Credits

- `body-render-front.jpg`, `body-render-side.jpg`, `body-render-back.jpg`, and the fake camera's `../sample_frontal.png` and `../sample_side.png`: rendered in Blender Cycles from the Apparule body3d export of the `chosen` preset (Anny, NAVER Labs, code Apache-2.0, assets CC0), the one chosen model: the Live tile woman's short cropped hair and deep brown skin. The body renders carry the chest, waist and hip rings placed on the mesh, and the anchors where each ring meets the body (`body_repository_fake.dart`) start the leader lines. The two camera frames are framed by `api/segmentation/body3d/tools/guide_fit.py` so the body stands inside the Body Capture outline guide, head and feet on its top and bottom.

- `body-sample.glb`: the sample body of the landing page (`chosen`, the Apparule body3d export, Anny: NAVER Labs, code Apache-2.0, assets CC0), the dev build's stand-in for a body fitted to a person.

- `body-render-*-men.jpg`, `body-render-*-neutral.jpg`, `body-sample-men.glb` and `body-sample-neutral.glb`: the same look (short cropped hair, deep brown skin) on a man's and on the unisex Anny body (body3d export, `gender` 0 and 0.5), the dev build's stand-ins for the body of an account that chose Man or the Unisex body (R118).
