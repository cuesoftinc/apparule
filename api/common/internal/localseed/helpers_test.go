package localseed

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func reelsDir(t *testing.T, keys ...string) string {
	t.Helper()
	dir := t.TempDir()
	for _, k := range keys {
		if err := os.MkdirAll(filepath.Join(dir, k), 0o755); err != nil {
			t.Fatal(err)
		}
		for _, f := range []string{"master.m3u8", "v0.m3u8", "poster.jpg", "source.mp4", "seg00.ts"} {
			if err := os.WriteFile(filepath.Join(dir, k, f), []byte(k+f), 0o644); err != nil {
				t.Fatal(err)
			}
		}
	}
	return dir
}

func read(t *testing.T, db *repository.DB, accountID string, fn func(ctx context.Context, tx pgx.Tx) error) {
	t.Helper()
	ctx := context.Background()
	if err := db.AsAccount(ctx, accountID, func(tx pgx.Tx) error { return fn(ctx, tx) }); err != nil {
		t.Fatal(err)
	}
}

func principalOf(t *testing.T, db *repository.DB, username string) *service.Principal {
	t.Helper()
	var p *service.Principal
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		id, err := repository.AccountByUsername(context.Background(), tx, username)
		if err != nil {
			return err
		}
		p, err = repository.LoadPrincipal(context.Background(), tx, id)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return p
}
