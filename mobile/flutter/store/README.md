# Store Graphics

The listing graphics for the App Store and Google Play. Every file is written
by `node tool/gen_store_graphics.mjs` (run from `mobile/flutter/`) from the
approved brand sources, and the script ends with measured checks (exit 3 on a
failure). `test/store/store_graphics_test.dart` guards the file rules.

| File                                       | Store       | Size        | Format                                 | Source                                                                                                                                  |
| ------------------------------------------ | ----------- | ----------- | -------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `app-store/app-store-icon-1024.png`        | App Store   | 1024 x 1024 | PNG, sRGB, RGB (no alpha), square      | the pixels of `assets/brand/icon_ios.png`, unchanged                                                                                    |
| `google-play/play-icon-512.png`            | Google Play | 512 x 512   | PNG, sRGB, 32-bit RGBA, opaque, square | `assets/brand/icon_ios.png` scaled to 512 (Lanczos)                                                                                     |
| `google-play/feature-graphic-1024x500.png` | Google Play | 1024 x 500  | PNG, sRGB, 24-bit RGB (no alpha)       | `assets/brand/src/wordmark-light.svg`, the landing `HERO.eyebrow` and `HERO.headline` (`web/src/components/landing/landing-content.ts`) |

Both stores round the icon themselves, so neither file carries rounded
corners. App Store Connect takes the app icon from the build's asset catalog
(`ios/Runner/Assets.xcassets/AppIcon.appiconset`, drawn from the same
`icon_ios.png`); the 1024 file here is the same picture for any place that
asks for it separately. Play Console takes the 512 icon and the feature
graphic on Main store listing.

The feature graphic is the landing hero in one calm frame: the wordmark, the
eyebrow in accent/pressed (Plus Jakarta Sans 600, 22 px) and the headline in
text/primary (Space Grotesk 700, 76 px) on the bg/ground tone, every word
inside a 96 x 64 px margin. Its words are read from the landing copy, so a
change there is a change here on the next run.

## Screenshots

Screenshots are taken from the store build on a device, not drawn here.

| Store       | Device               | Required                  | Size (portrait)              | Rules                                                                                                    |
| ----------- | -------------------- | ------------------------- | ---------------------------- | -------------------------------------------------------------------------------------------------------- |
| App Store   | iPhone 6.9 inch      | yes, 1 to 10              | 1320 x 2868 (or 1290 x 2796) | PNG or JPEG, no alpha; the store build (display name Apparule)                                           |
| App Store   | iPad 13 inch         | yes, the app runs on iPad | 2064 x 2752 (or 2048 x 2732) | same                                                                                                     |
| Google Play | Phone                | yes, 2 to 8               | 1080 x 1920 (9:16)           | PNG or JPEG, 24-bit, no alpha; sides 320 to 3840 px; long side at most twice the short; taken on Android |
| Google Play | 7 and 10 inch tablet | no                        | 1200 x 1920 and 1600 x 2560  | same, sides 1080 to 7680 px                                                                              |

Regenerate after a change to the icon, the wordmark or the landing hero:

```sh
cd mobile/flutter
node tool/gen_store_graphics.mjs
```
