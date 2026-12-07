# Local seed photographs

`make seed-local` reads `dev/seed/images/avatars/<username>.jpg` (640 px square) and `dev/seed/images/posts/<post key>.jpg` (1350 by 1688). They are generated photographs of fictional people (Higgsfield Soul 2), about 66 MB, so the folder is git-ignored.

`make seed-images SEED_IMAGES_SRC=<folder>` fills it from a folder of the generated files (`avatar-<username>.jpg`, `post-<post key>.jpg`, `<post key>.jpg`).

The accounts, posts, captions, prices and the prompt behind each photograph are in `api/common/internal/localseed/spec.json`. A post whose photograph is missing is skipped, and the next run adds it.

## Seed Reels

`make seed-local` reads `dev/seed/reels/<reel key>/{master.m3u8,v0.m3u8,seg*.ts,poster.jpg,source.mp4,info.json}` (git-ignored). `make seed-reels-fetch` downloads each clip listed in `api/common/internal/localseed/reel_sources.json` (source page, author, licence and download date per clip; free licences that allow commercial use without attribution) into `SEED_REELS_SRC`, cuts it to 9:16, 720x1280 and at most 20 s, and deletes the original. `make seed-reels` then builds the HLS ladders and posters. The Reels, their captions, looks and reactions are in `spec.json` under `reels`.

The footage has no model releases: it is for the local seed only and is never shipped. `make seed-reels-fetch` and `make seed-reels` refuse to run for any `SEED_TARGET` other than `local`, or where `K_SERVICE`, `KUBERNETES_SERVICE_HOST`, `CI` or `GITHUB_ACTIONS` is set.

## Seeding the sandbox

`make seed-sandbox` and `make seed-sandbox-remove` load or remove the same set on the CueLABS sandbox (ruling C76), as a plan unless `CONFIRM=sandbox`. The photographs are the ones above; Reels are never loaded there. The steps, the guard and what stays out are in `docs/deploy-runbook.md` §9.1.
