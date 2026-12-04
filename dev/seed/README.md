# Local seed photographs

`make seed-local` reads `dev/seed/images/avatars/<username>.jpg` (640 px square) and `dev/seed/images/posts/<post key>.jpg` (1350 by 1688). They are generated photographs of fictional people (Higgsfield Soul 2), about 66 MB, so the folder is git-ignored.

`make seed-images SEED_IMAGES_SRC=<folder>` fills it from a folder of the generated files (`avatar-<username>.jpg`, `post-<post key>.jpg`, `<post key>.jpg`).

The accounts, posts, captions, prices and the prompt behind each photograph are in `api/common/internal/localseed/spec.json`. A post whose photograph is missing is skipped, and the next run adds it.
