# See It First posters

Start (track progress 0) and finished (progress 1) frames of each scene, per theme and band, read from the scene's own canvas in headless Chromium on the Apple GPU (Metal), AVIF quality 60. Each is twice its band's canvas box and has the box's shape, which the canvas keeps at every viewport, so a poster frames the figure exactly as the live canvas does.

| Band    | Viewport                                                                      | Canvas box   | File        |
| ------- | ----------------------------------------------------------------------------- | ------------ | ----------- |
| desktop | 1440 × 900 at 2×                                                              | 690 × 740    | 1380 × 1480 |
| tablet  | 834 × 1112 at 2×                                                              | 463.75 × 580 | 928 × 1160  |
| phone   | 393 × 852, the box drawn at 722 × 902 at 1× (the phone renderer caps at 1.5×) | 361 × 451    | 722 × 902   |

Rendered on 8 Dec 2026 from today's scenes (integration 720cbd19 plus web/landing-rebuild-p5a). The runway posters were rendered again the same day from the merged runway venue scene (the venue plates and the 3D walker, d298bb88), on the same GPU path, so the fallback shows the scene the canvas draws. They are re-rendered when candidate B's scenes land (P5b), with the D4 bounding-box file `body-end-bounds.json`.
