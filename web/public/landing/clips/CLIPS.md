# Landing Clips (A1)

Real recordings of the Apparule app (dev flavor over its sample world) for the landing devices (spec 1.7). Recorded 7 Dec 2026 from integration commit `720cbd19` on an iPhone 17 Pro simulator (iOS 27.2, 1206 × 2622, status bar 9:41 with full signal and battery), with no debug banner and no QC control, driven by a scripted walk. 60 fps, no audio. Per clip and theme: `<clip>-<theme>-704.webm` and `-512.webm` (AV1), `-704.mp4` and `-512.mp4` (H.264 High, faststart), `-first.avif` and `-last.avif` (704 w posters; the last frame is the still).

| # | Clip | Theme | Commit | Length | Frame | 704 webm | 704 mp4 | 512 webm | 512 mp4 | First | Last | Shows |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `capture` | light | 720cbd19 | 7.3 s | 704 × 1530, 512 × 1114 | 489 KB | 380 KB | 332 KB | 253 KB | 28 KB | 24 KB | Body Capture front photo: outline guide, Ready to Capture, Timer on, the 3-2-1 countdown, then the side-photo prompt |
| 1 | `capture` | dark | 720cbd19 | 7.2 s | 704 × 1530, 512 × 1114 | 499 KB | 384 KB | 346 KB | 256 KB | 29 KB | 25 KB | Body Capture front photo: outline guide, Ready to Capture, Timer on, the 3-2-1 countdown, then the side-photo prompt |
| 2 | `measurements` | light | 720cbd19 | 6.3 s | 704 × 1530, 512 × 1114 | 458 KB | 491 KB | 330 KB | 352 KB | 23 KB | 23 KB | Side photo taken, Measuring (the photo check), Your Measurements with one-decimal values, a scroll, Save to Vault, the vault Measured Today |
| 2 | `measurements` | dark | 720cbd19 | 6.3 s | 704 × 1530, 512 × 1114 | 455 KB | 491 KB | 333 KB | 363 KB | 25 KB | 17 KB | Side photo taken, Measuring (the photo check), Your Measurements with one-decimal values, a scroll, Save to Vault, the vault Measured Today |
| 5 | `request` | light | 720cbd19 | 4.3 s | 704 × 1530, 512 × 1114 | 256 KB | 195 KB | 175 KB | 141 KB | 35 KB | 15 KB | Review Your Request (outfit, snapshot, delivery, notes), Submit Request, Request Sent |
| 5 | `request` | dark | 720cbd19 | 4.2 s | 704 × 1530, 512 × 1114 | 239 KB | 190 KB | 166 KB | 138 KB | 33 KB | 14 KB | Review Your Request (outfit, snapshot, delivery, notes), Submit Request, Request Sent |
| 6 | `designer-profile` | light | 720cbd19 | 5.6 s | 704 × 1530, 512 × 1114 | 650 KB | 420 KB | 403 KB | 260 KB | 46 KB | 46 KB | Kemi Aso-Ebi House profile: counts, Follow to Following (6 to 7 followers), the looks grid |
| 6 | `designer-profile` | dark | 720cbd19 | 5.6 s | 704 × 1530, 512 × 1114 | 640 KB | 420 KB | 397 KB | 261 KB | 45 KB | 45 KB | Kemi Aso-Ebi House profile: counts, Follow to Following (6 to 7 followers), the looks grid |
| 7 | `orders` | light | 720cbd19 | 8.5 s | 704 × 1530, 512 × 1114 | 889 KB | 1004 KB | 591 KB | 736 KB | 36 KB | 36 KB | Designer Orders (As Designer), open the In Progress order, Mark Shipped, the status moves to Shipped |
| 7 | `orders` | dark | 720cbd19 | 8.5 s | 704 × 1530, 512 × 1114 | 851 KB | 854 KB | 536 KB | 664 KB | 34 KB | 35 KB | Designer Orders (As Designer), open the In Progress order, Mark Shipped, the status moves to Shipped |
| 8 | `vault` | light | 720cbd19 | 7.0 s | 704 × 1530, 512 × 1114 | 399 KB | 428 KB | 284 KB | 324 KB | 25 KB | 25 KB | Account and Data, open Measurement Vault, the private vault with its values and the consent note |
| 8 | `vault` | dark | 720cbd19 | 7.0 s | 704 × 1530, 512 × 1114 | 362 KB | 434 KB | 268 KB | 314 KB | 24 KB | 21 KB | Account and Data, open Measurement Vault, the private vault with its values and the consent note |
| 9 | `reels-ios` | light | 720cbd19 | 5.7 s | 704 × 1530, 512 × 1114 | 675 KB | 1100 KB | 452 KB | 683 KB | 35 KB | 34 KB | Reels: Atelier Ifeoma's reel, one swipe to Kemi Aso-Ebi House's reel |
| 9 | `reels-ios` | dark | 720cbd19 | 5.7 s | 704 × 1530, 512 × 1114 | 668 KB | 1001 KB | 450 KB | 639 KB | 36 KB | 35 KB | Reels: Atelier Ifeoma's reel, one swipe to Kemi Aso-Ebi House's reel |

## Not Recorded

| # | Clip | Why |
| --- | --- | --- |
| 3 | `body` | Your Body (Front, Side, Back) opens only beside the measurements in an expanded (iPad) window; the iPhone app has no route to it |
| 4 | `try-on` | Try On from a look sheet always opens the fixed Ankara Mermaid Dress by Ade Couture, whatever look was opened, and its fit labels truncate ("Tight at Bu…"); the feed post's Fits You badge opens nothing |
| 10 | `feed-android` | The owner's Samsung was not reachable over adb (no mdns service), and no emulator is used |

## Notes

- The sample world has no Kola Studio, Atelier Zainab or House of Adé account (D1): clip 6 shows Kemi Aso-Ebi House, the seed designer with the most looks (5), so its grid does not scroll.
- Sample reels are posters with a progress bar, not video, so clip 9's reels do not move; only the swipe does.
- Remake: `~/work/landing-a1-recipe/remake.sh` (scripts in that folder: clips/*.json, take.sh, encode.sh).
