package localseed

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"regexp"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

var garmentColour = regexp.MustCompile(`^#[0-9a-fA-F]{6}$`)

// garmentSeed is one finished 3D garment: <GarmentsDir>/<post key>.glb with
// <post key>.json beside it ({"wearer": "female"|"male", "colour": "#rrggbb"}).
type garmentSeed struct {
	post   *postState
	glb    []byte
	key    string
	wearer string
	colour string
}

// garmentKey names a seeded garment by its post and its own bytes: a re-seed with a re-textured glb is a
// new key, so a new signed URL, and the phone's copy kept by URL path (mobile local_glb.dart) and every
// cache on the way are never served the old garment. Remove lists the post's folder, so it needs no hash.
func (r *run) garmentKey(st *postState, glb []byte) string {
	sum := sha256.Sum256(glb)
	return fmt.Sprintf("%s%s-%s.glb", r.garmentDir(st.id), st.spec.Key, hex.EncodeToString(sum[:6]))
}

// garmentDir is the folder of a post's 3D garments, with its closing slash.
func (r *run) garmentDir(postID string) string {
	return fmt.Sprintf("%s/media/garment3d/%s/", r.prefix, postID)
}

// loadGarments reads every 3D garment that is there for a seeded post. A post
// without one is left for the worker's backfill.
func (r *run) loadGarments() ([]garmentSeed, error) {
	if r.o.GarmentsDir == "" {
		return nil, nil
	}
	var out []garmentSeed
	for _, st := range r.posts {
		glb, err := os.ReadFile(filepath.Join(r.o.GarmentsDir, st.spec.Key+".glb"))
		if errors.Is(err, os.ErrNotExist) {
			continue
		}
		if err != nil {
			return nil, fmt.Errorf("seed garment %s: %w", st.spec.Key, err)
		}
		raw, err := os.ReadFile(filepath.Join(r.o.GarmentsDir, st.spec.Key+".json"))
		if err != nil {
			return nil, fmt.Errorf("seed garment %s needs its .json: %w", st.spec.Key, err)
		}
		var meta struct{ Wearer, Colour string }
		if err := json.Unmarshal(raw, &meta); err != nil {
			return nil, fmt.Errorf("seed garment %s: %w", st.spec.Key, err)
		}
		if (meta.Wearer != "female" && meta.Wearer != "male") || !garmentColour.MatchString(meta.Colour) {
			return nil, fmt.Errorf("seed garment %s: wearer and colour are not valid", st.spec.Key)
		}
		out = append(out, garmentSeed{post: st, glb: glb, key: r.garmentKey(st, glb), wearer: meta.Wearer, colour: meta.Colour})
	}
	return out, nil
}

func (r *run) putGarmentObjects(store storage.Store, gs []garmentSeed) error {
	for _, g := range gs {
		if err := store.Put(r.ctx, g.key, g.glb, "model/gltf-binary"); err != nil {
			return fmt.Errorf("store %s: %w", g.key, err)
		}
	}
	return nil
}

// garments writes the ready row of each seeded 3D garment: Try On is on for
// the post, as it is once the worker's result lands (ruling R10).
func (r *run) garments(tx pgx.Tx, gs []garmentSeed) error {
	for _, g := range gs {
		if _, err := tx.Exec(r.ctx, `INSERT INTO post_garment3d (post_id, source, status, job_id, glb_key, wearer, base_colour, ready_at)
			VALUES ($1, 'post', 'ready', $2, $3, $4, $5, now())
			ON CONFLICT (post_id) DO UPDATE SET status = 'ready', glb_key = EXCLUDED.glb_key, wearer = EXCLUDED.wearer,
				base_colour = EXCLUDED.base_colour, reason = NULL, ready_at = now(), updated_at = now()`,
			g.post.id, "seed-"+g.post.spec.Key, g.key, g.wearer, g.colour); err != nil {
			return fmt.Errorf("seed garment %s: %w", g.post.spec.Key, err)
		}
	}
	return nil
}
