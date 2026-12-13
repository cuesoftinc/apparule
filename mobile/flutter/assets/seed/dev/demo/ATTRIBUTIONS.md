# Demo fixtures

`body-render-*.jpg` and `try-on-render.jpg` are the fixtures of the body viewer and try-on screens
(mobile-implementation.md §6). People, looks and post photographs are in `social/`.

## Credits

- `body-render-front.jpg`, `body-render-side.jpg`, `body-render-back.jpg`, and the fake camera's `../sample_frontal.png` and `../sample_side.png`: rendered in Blender Cycles from the Apparule body3d export of the `chosen` preset (Anny, NAVER Labs, code Apache-2.0, assets CC0), the baseline woman F1 (R154): a sculpted, photo-textured head on the measurable body, deep brown skin. The body renders carry the chest, waist and hip rings placed on the mesh, and the anchors where each ring meets the body (`body_repository_fake.dart`) start the leader lines. The camera frames of each body (`../sample_frontal*.png`, `../sample_side*.png`: the woman, `_men`, `_neutral`) are made by `api/segmentation/body3d/tools/capture_guide.py`, which also traces that body's silhouette into the Body Capture guide (`capture_outline_paths.dart`), so the dashes follow the body in the photo all round.

- `body-sample.glb`: the sample body of the landing page (preset `f1`, the Apparule body3d export, Anny: NAVER Labs, code Apache-2.0, assets CC0; head photos: the product owner's), the dev build's stand-in for a body fitted to a person.

- `body-render-*-men.jpg`, `body-render-*-neutral.jpg`, `body-sample-men.glb` and `body-sample-neutral.glb`: the baseline characters on a man's body (M1) and on the unisex Anny body (F1's head, `gender` 0.5; body3d export), the dev build's stand-ins for the body of an account that chose Man or the Unisex body (R118).
