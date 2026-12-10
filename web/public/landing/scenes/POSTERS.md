# See It First posters

Start (track progress 0) and finished (progress 1) frames of each scene, per theme and band, read from the scene's own canvas in headless Chromium on the Apple GPU (Metal), AVIF quality 60. Each is twice its band's canvas box and has the box's shape, which the canvas keeps at every viewport, so a poster frames the figure exactly as the live canvas does.

| Band    | Viewport                                                                      | Canvas box   | File        |
| ------- | ----------------------------------------------------------------------------- | ------------ | ----------- |
| desktop | 1440 × 900 at 2×                                                              | 690 × 740    | 1380 × 1480 |
| tablet  | 834 × 1112 at 2×                                                              | 463.75 × 580 | 928 × 1160  |
| phone   | 393 × 852, the box drawn at 722 × 902 at 1× (the phone renderer caps at 1.5×) | 361 × 451    | 722 × 902   |

Rendered again on 10 Dec 2026 from integration `871ea69db`, so the body shows the chosen model (`models/chosen.glb`, R108 and R111) and no afro body is left. The scene canvases of the restored 8 Dec landing are read with their canvas forced to the box above (CSS `width` and `height`), so every file keeps the size and shape of the poster it replaces. Chromium on the Apple GPU (Metal), dev server of the same tree, progress 0 and 1 of each track after the smoothing settles. The runway posters were dropped with the runway scene.

Remake: `~/work/apparule-chosen-media/tools/render-posters.cjs` (needs the web app serving; `BASE`, `OUT` and `ONLY=desktop-light` style filters).
