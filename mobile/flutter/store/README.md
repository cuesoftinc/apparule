# Store Graphics

The listing graphics for the App Store and Google Play. Every file is written
by `make store-graphics` (`tool/gen_store_graphics.mjs`) from the approved
brand sources, and the script ends with measured checks (exit 3 on a
failure). `test/store/store_graphics_test.dart` guards the file rules and
fails in CI when the feature graphic no longer matches its sources or the
Figma frame's render.

| File                                       | Store       | Size        | Format                                 | Source                                                                                                                         |
| ------------------------------------------ | ----------- | ----------- | -------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `app-store/app-store-icon-1024.png`        | App Store   | 1024 x 1024 | PNG, sRGB, RGB (no alpha), square      | the pixels of `assets/brand/icon_ios.png`, unchanged                                                                           |
| `google-play/play-icon-512.png`            | Google Play | 512 x 512   | PNG, sRGB, 32-bit RGBA, opaque, square | `assets/brand/icon_ios.png` scaled to 512 (Lanczos)                                                                            |
| `google-play/feature-graphic-1024x500.png` | Google Play | 1024 x 500  | PNG, sRGB, 24-bit RGB (no alpha)       | the Figma frame (below), with the landing `HERO.eyebrow` and `HERO.headline` (`web/src/components/landing/landing-content.ts`) |

Both stores round the icon themselves, so neither file carries rounded
corners. App Store Connect takes the app icon from the build's asset catalog
(`ios/Runner/Assets.xcassets/AppIcon.appiconset`, drawn from the same
`icon_ios.png`); the 1024 file here is the same picture for any place that
asks for it separately. Play Console takes the 512 icon and the feature
graphic on Main store listing.

## Feature Graphic

The master is the frame "Play Feature Graphic · 1024 x 500" in Figma file A
(page Store Listing, section Google Play · Feature Graphic, node `1310:22`):
the Logo wordmark instance (52 px tall), the eyebrow in Store/Feature Eyebrow
(Plus Jakarta Sans SemiBold 40/48, accent/pressed; the file has no Plus
Jakarta Sans style at 40 px or more) and the headline in the landing's own
Landing Hero style (Space Grotesk Bold 64/68, text/primary) on bg/ground.
Nothing on the 1024 px canvas is under 40 px, so the eyebrow still reads
(about 14 dp) where Play shows the graphic at phone width. The Logo's
letters are one outlined vector (Letters), not a text layer: their x-height
over Space Grotesk's x-height ratio puts them at about 54 px at 52 px tall
(37 px in the 36 px Logo main), measured from `wordmark-light.svg` by the
generator and the test.

| File                                   | What it is                                                       |
| -------------------------------------- | ---------------------------------------------------------------- |
| `source/feature-graphic.figma.json`    | the frame's layout, type and colours, read from the frame        |
| `source/feature-graphic.figma.png`     | the frame's own 1x render                                        |
| `source/feature-graphic.manifest.json` | the words, the input hashes and the picture hash of the last run |

The generator lays the picture out at the frame's coordinates with the words
from `HERO`, fails when the frame's words differ from `HERO`, and compares the
picture with the frame's render. The test makes the same comparison in CI:
each element's ink box within 2 px and its ink within 10% of the render's,
no 32 px tile with a mean channel difference over 12, and the whole picture
at most 1. It also fails when `HERO`, the frame spec, the fonts, the
wordmark or the generator change without a rerun, when the committed
picture is not the one the generator wrote, and when any type, the
wordmark's letters included, reads under 40 px. After a change to the frame, read its layout into
`feature-graphic.figma.json`, export its render, then run
`make store-graphics`.

## Screenshots

Screenshots are taken from the store build on a device, not drawn here.

| Store       | Device               | Required                  | Size (portrait)              | Rules                                                                                                    |
| ----------- | -------------------- | ------------------------- | ---------------------------- | -------------------------------------------------------------------------------------------------------- |
| App Store   | iPhone 6.9 inch      | yes, 1 to 10              | 1320 x 2868 (or 1290 x 2796) | PNG or JPEG, no alpha; the store build (display name Apparule)                                           |
| App Store   | iPad 13 inch         | yes, the app runs on iPad | 2064 x 2752 (or 2048 x 2732) | same                                                                                                     |
| Google Play | Phone                | yes, 2 to 8               | 1080 x 1920 (9:16)           | PNG or JPEG, 24-bit, no alpha; sides 320 to 3840 px; long side at most twice the short; taken on Android |
| Google Play | 7 and 10 inch tablet | no                        | 1200 x 1920 and 1600 x 2560  | same, sides 1080 to 7680 px                                                                              |

Regenerate after a change to the icon, the wordmark, the Figma frame or the
landing hero with `make store-graphics`. The mark and the dark mark each live
twice, as `assets/brand/src/mark.svg` and `assets/brand/src/mark-dark.svg` with
their web twins `web/public/brand/mark.svg` and `web/public/brand/mark-dark.svg`:
change both copies, then run `make brand-assets` first. It redraws the brand
PNGs and the iOS Icon Composer bundle (`ios/Runner/AppIcon.icon`) from the
mobile `mark.svg`, the dark iOS icon (`icon_ios_dark.png`) from the mobile
`mark-dark.svg`, and rewrites `web/src/app/icon.svg` and redraws the web favicon
and apple-touch icon from the web `mark.svg`; each writes the manifest its test
checks. The splash layers (`mark-ring.svg`, `mark-a.svg`), the wordmarks and
the social card are drawn by hand, so edit them too:
`web/src/app/brand-assets.test.ts` fails when the twins differ or when any of
them stops carrying the mark's ring and a.
