package repository

import (
	"context"
	"encoding/json"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// TryOnFacts is what Try On reads beside the post: the garment its designer
// described (nil before one is), the designer's account and stored location
// (the service decides what of it the caller sees) and the caller's saved
// choice (nil before one is saved).
type TryOnFacts struct {
	Garment           *model.TryOnGarment
	DesignerAccountID string
	Location          *model.Location
	Choice            *model.TryOnChoice
	Garment3D         *Garment3DRow
	// Render is the viewer's own latest picture of the post (nil before one).
	Render *TryOnRenderRow
}

// GetTryOnFacts reads the garment, the designer's account and location and
// viewerID's choice for postID. The caller has already checked the post is
// visible.
func GetTryOnFacts(ctx context.Context, tx pgx.Tx, viewerID, postID string) (*TryOnFacts, error) {
	var out TryOnFacts
	var location []byte
	if err := tx.QueryRow(ctx, `SELECT a.id, a.profile_location
		FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $1 AND d.kind = 'designer'`, postID).Scan(&out.DesignerAccountID, &location); err != nil {
		return nil, translate(err)
	}
	if len(location) > 0 {
		var loc model.Location
		if err := json.Unmarshal(location, &loc); err != nil {
			return nil, err
		}
		loc.City = strings.TrimSpace(loc.City)
		out.Location = &loc
	}
	var g model.TryOnGarment
	var fabrics, colours, points []byte
	err := tx.QueryRow(ctx, `SELECT title, fabrics, colours, fit_points, size_label, size_note FROM post_garment WHERE post_id = $1`, postID).
		Scan(&g.Title, &fabrics, &colours, &points, &g.SizeLabel, &g.SizeNote)
	switch {
	case err == pgx.ErrNoRows:
	case err != nil:
		return nil, err
	default:
		if err := unmarshalAll(fabrics, &g.Fabrics, colours, &g.Colours, points, &g.FitPoints); err != nil {
			return nil, err
		}
		out.Garment = &g
	}
	if out.Garment3D, err = GetGarment3D(ctx, tx, postID); err != nil {
		return nil, err
	}
	if out.Render, err = LatestTryOnRender(ctx, tx, viewerID, postID); err != nil {
		return nil, err
	}
	var c model.TryOnChoice
	err = tx.QueryRow(ctx, `SELECT fabric_id, colour_id, saved_at FROM try_on_choice WHERE account_id = $1 AND post_id = $2`, viewerID, postID).
		Scan(&c.FabricID, &c.ColourID, &c.SavedAt)
	switch {
	case err == pgx.ErrNoRows:
	case err != nil:
		return nil, err
	default:
		out.Choice = &c
	}
	return &out, nil
}

func unmarshalAll(pairs ...any) error {
	for i := 0; i+1 < len(pairs); i += 2 {
		if err := json.Unmarshal(pairs[i].([]byte), pairs[i+1]); err != nil {
			return err
		}
	}
	return nil
}

// SetPostGarment stores the garment of postID (the post's designer only,
// by policy).
func SetPostGarment(ctx context.Context, tx pgx.Tx, postID string, g model.TryOnGarment) error {
	_, err := tx.Exec(ctx, `INSERT INTO post_garment (post_id, title, fabrics, colours, fit_points, size_label, size_note)
		VALUES ($1, $2, $3, $4, $5, $6, $7)
		ON CONFLICT (post_id) DO UPDATE SET title = EXCLUDED.title, fabrics = EXCLUDED.fabrics, colours = EXCLUDED.colours,
			fit_points = EXCLUDED.fit_points, size_label = EXCLUDED.size_label, size_note = EXCLUDED.size_note, updated_at = now()`,
		postID, g.Title, jsonArray(g.Fabrics), jsonArray(g.Colours), jsonArray(g.FitPoints), g.SizeLabel, g.SizeNote)
	return translate(err)
}

func jsonArray(v any) []byte {
	if b := jsonOrNil(v); b != nil {
		return b
	}
	return []byte("[]")
}

// SetTryOnChoice stores accountID's fabric and colour for postID and
// returns what was stored.
func SetTryOnChoice(ctx context.Context, tx pgx.Tx, accountID, postID string, fabricID, colourID *string) (*model.TryOnChoice, error) {
	var c model.TryOnChoice
	err := tx.QueryRow(ctx, `INSERT INTO try_on_choice (account_id, post_id, fabric_id, colour_id) VALUES ($1, $2, $3, $4)
		ON CONFLICT (account_id, post_id) DO UPDATE SET fabric_id = EXCLUDED.fabric_id, colour_id = EXCLUDED.colour_id, saved_at = now()
		RETURNING fabric_id, colour_id, saved_at`, accountID, postID, fabricID, colourID).Scan(&c.FabricID, &c.ColourID, &c.SavedAt)
	return &c, translate(err)
}

// FxRates lists the stored exchange rates as naira per whole unit, by
// currency.
func FxRates(ctx context.Context, tx pgx.Tx) ([]model.FxRate, error) {
	rows, err := tx.Query(ctx, `SELECT currency, ngn_per_unit::float8, as_of FROM ad_fx_rate ORDER BY currency`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []model.FxRate{}
	for rows.Next() {
		var r model.FxRate
		if err := rows.Scan(&r.Currency, &r.PerUnit, &r.AsOf); err != nil {
			return nil, err
		}
		r.Currency = strings.TrimSpace(r.Currency)
		out = append(out, r)
	}
	return out, rows.Err()
}
