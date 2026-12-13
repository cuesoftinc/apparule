package repository

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// GetCuepriseStore reads a designer's connected store, or ErrNotFound.
func GetCuepriseStore(ctx context.Context, tx pgx.Tx, designerID string) (*model.CuepriseStore, error) {
	var s model.CuepriseStore
	err := tx.QueryRow(ctx, `SELECT name, logo_url, storefront_url, api_url FROM cueprise_store WHERE designer_id = $1`, designerID).
		Scan(&s.Name, &s.LogoURL, &s.StorefrontURL, &s.APIURL)
	if err != nil {
		return nil, translate(err)
	}
	return &s, nil
}

// SetCuepriseStore connects (or replaces) a designer's store.
func SetCuepriseStore(ctx context.Context, tx pgx.Tx, designerID string, s model.CuepriseStore) error {
	_, err := tx.Exec(ctx, `INSERT INTO cueprise_store (designer_id, api_url, storefront_url, name, logo_url)
		VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (designer_id) DO UPDATE SET api_url = EXCLUDED.api_url, storefront_url = EXCLUDED.storefront_url,
			name = EXCLUDED.name, logo_url = EXCLUDED.logo_url, connected_at = now()`,
		designerID, s.APIURL, s.StorefrontURL, s.Name, s.LogoURL)
	return err
}

// DeleteCuepriseStore disconnects a designer's store.
func DeleteCuepriseStore(ctx context.Context, tx pgx.Tx, designerID string) error {
	_, err := tx.Exec(ctx, `DELETE FROM cueprise_store WHERE designer_id = $1`, designerID)
	return err
}
