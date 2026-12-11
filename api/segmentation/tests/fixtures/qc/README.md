# Golden capture-QC set

Synthetic photos for `tests/test_golden_qc.py` (docs/capture-qc.md section 6). Every image is drawn by `generate.py` from a recipe: a plain background and a
textured silhouette, or a gradient landscape, or a file that is no picture. No photograph is used and no real person appears, so there is no consent to hold.

Licence: the files are generated work of this repository and carry the repository's licence.

`manifest.json` lists the cases: a front and a side photo each and the answer the QC tables give. Rewrite the set with `make golden-qc` after changing a
recipe; the test fails when the committed manifest differs from the generator's.
