# 3D body assets and licences

Every asset behind the 3D body (`GET /api/v1/me/body`). Commercial use is allowed by every licence below; no non-commercial asset (SMPL, SMPL-X) is loaded (ruling C5). Every exported `.glb` carries the same table in `extras.apparule.licences`.

| Asset | What it is | Author and source | Licence | Commercial use |
| --- | --- | --- | --- | --- |
| Body mesh, blend shapes, rig | The Anny body model, female, male and neutral through its gender axis | NAVER Corporation, https://github.com/naver/anny (code), MPFB2 / MakeHuman base mesh (assets) | code Apache-2.0, assets CC0 1.0 | yes |
| Lip, ear, eyelid and nail masks | MPFB2 textures shipped with Anny | MPFB2, via Anny | CC0 1.0 | yes |
| Eyebrows (`eyebrow001` to `eyebrow004`), eyelashes (`eyelashes01`), eyes (`high-poly` and the eye colour textures) | MakeHuman proxy meshes and textures | MakeHuman community, https://static.makehumancommunity.org/assets/assetpacks/makehuman_system_assets.html (pack pinned by SHA-256 in `fetch_assets.py`) | CC0 1.0 | yes |
| Studio lighting HDRI | `studio_small_09`, applied by the viewers and the renders | Sergej Majboroda, Poly Haven, https://polyhaven.com/a/studio_small_09 | CC0 1.0 | yes |
| Hair: afro, twists, locs, braids, low cut, fade, bald, straight, wavy, bob, side part, crop | Strands grown on the scalp from the head's geometry, then shell layers for the viewers | Written for this repository (`hair.py`, `hair_shells.py`); no third-party hair mesh | repository licence | yes |
| Hijab and head wrap | Cloth cut from the head's own surface and lifted off the skin, with a knit tile | Written for this repository (`headwear.py`, `garments.py`) | repository licence | yes |
| Skin tones (very light, light, light medium, medium, medium deep, deep, very deep, ebony) and the skin maps | Melanin and blood model, pores, creases; computed per body | Written for this repository (`skin_model.py`, `textures.py`); the MakeHuman nude photographic skins are deliberately not used | repository licence | yes |
| Character heads F1 and M1 (face shape, photo skin texture, hair volume) | Fitted from the three reference photos each character was chosen from (front, three-quarter, side), then projected into the head's own 4096 by 2048 texture | Reference photos supplied by the product owner; fitted by `tools/character_fit.py`, `character_bake.py`, `character_hair.py` and loaded by `character.py`; the face landmark and body-part models used to fit them (MediaPipe) run only offline and ship nowhere | repository licence (photos: the product owner's) | yes |
| Hair cards of the characters | Curved cards in layers between the skull and the photo-carved outer hair surface, with a coiled-hair texture drawn procedurally | Written for this repository (`haircards.py`); no third-party hair art | repository licence | yes |
| Fitted tee, shorts and fabric tiles | The base clothing worn by every body | Written for this repository (`garments.py`) | repository licence | yes |

The hair set was chosen to suit the audience of the product, and every style is procedural, so it has no licence to carry beyond the repository's own: hair colours (black, dark brown, brown, auburn, burgundy, blonde, grey, white) and head wrap fabrics (ivory, black, navy, sage, terracotta, dusty rose) are colours, not assets.
