package localseed

import (
	"context"
	"fmt"
	"sort"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

// Plan is what a sandbox load would do, read from the spec, the photographs and
// the database without writing anything.
type Plan struct {
	Accounts, Designers, Posts, PostImages, Orders, Comments int
	Objects                                                  int
	Bytes                                                    int64
	PostsWithoutPhotograph                                   []string
	// Database is what the sandbox holds now.
	SeedAccountsNow, RealAccountsNow int
	// Blockers stop a write: migrations not applied, a real account on a seed
	// username, a fashion week the seed did not create.
	Blockers []string
}

// PlanLoad reads the photographs and the sandbox database (read only) and
// reports what a load would write and what stands in its way.
func PlanLoad(ctx context.Context, db *repository.DB, imagesDir string) (*Plan, error) {
	spec, err := Load()
	if err != nil {
		return nil, err
	}
	r := &run{ctx: ctx, o: Options{ImagesDir: imagesDir, Sandbox: true}, spec: spec, res: &Result{}, prefix: SandboxPrefix,
		posts: map[string]*postState{}, acc: map[string]*SpecAccount{}}
	if err := r.loadPhotos(); err != nil {
		return nil, err
	}
	r.planPosts()
	p := &Plan{Accounts: len(spec.Accounts) + 1, PostsWithoutPhotograph: r.res.PostsSkipped}
	for _, a := range spec.Accounts {
		if a.Kind == "designer" {
			p.Designers++
		}
	}
	p.Posts, p.PostImages = len(r.posts), len(r.posts)
	for _, st := range r.posts {
		p.Comments += len(st.spec.Comments)
	}
	for _, o := range spec.Orders {
		if r.posts[o.Post] != nil {
			p.Orders++
		}
	}
	for name, ph := range r.photos {
		if strings.HasPrefix(name, "posts/") || strings.HasPrefix(name, "avatars/") {
			p.Objects++
			p.Bytes += int64(len(ph.data))
		}
	}
	p.Blockers, p.SeedAccountsNow, p.RealAccountsNow, err = Preflight(ctx, db, spec)
	return p, err
}

// Preflight reads the sandbox database (a read-only transaction) and returns
// what blocks a load, with the count of seed and real accounts it holds.
func Preflight(ctx context.Context, db *repository.DB, spec *Spec) (blockers []string, seeded, real int, err error) {
	tx, err := db.Pool.BeginTx(ctx, pgx.TxOptions{AccessMode: pgx.ReadOnly})
	if err != nil {
		return nil, 0, 0, err
	}
	defer tx.Rollback(ctx) //nolint:errcheck // read only
	if _, err := tx.Exec(ctx, `SELECT set_config('app.bypass_rls', 'on', true)`); err != nil {
		return nil, 0, 0, err
	}
	var applied []string
	rows, err := tx.Query(ctx, `SELECT version FROM schema_migration`)
	if err != nil {
		return nil, 0, 0, fmt.Errorf("the sandbox database has no migrations table: apply the migrations first (%w)", err)
	}
	for rows.Next() {
		var v string
		if err := rows.Scan(&v); err != nil {
			return nil, 0, 0, err
		}
		applied = append(applied, v)
	}
	rows.Close()
	have := map[string]bool{}
	for _, v := range applied {
		have[v] = true
	}
	var behind []string
	for _, n := range migrations.Names() {
		if !have[n] {
			behind = append(behind, n)
		}
	}
	if len(behind) > 0 {
		return []string{fmt.Sprintf("%d migrations are not applied (first: %s): apply them before the load", len(behind), behind[0])}, 0, 0, nil
	}
	if err := tx.QueryRow(ctx, `SELECT count(*) FILTER (WHERE seed_set IS NOT NULL), count(*) FILTER (WHERE seed_set IS NULL) FROM account`).Scan(&seeded, &real); err != nil {
		return nil, 0, 0, err
	}
	names := make([]string, 0, len(spec.Accounts)+1)
	names = append(names, walker.Username)
	for _, a := range spec.Accounts {
		names = append(names, a.Username)
	}
	taken, err := queryStrings(ctx, tx, `SELECT username FROM account WHERE lower(username) = ANY($1) AND seed_set IS NULL ORDER BY 1`, names)
	if err != nil {
		return nil, 0, 0, err
	}
	if len(taken) > 0 {
		blockers = append(blockers, fmt.Sprintf("%d seed usernames belong to real accounts: %s", len(taken), strings.Join(taken, ", ")))
	}
	slugs, err := fashionWeekSlugs()
	if err != nil {
		return nil, 0, 0, err
	}
	foreign, err := queryStrings(ctx, tx, `SELECT slug FROM fashion_week w WHERE slug = ANY($1) AND NOT EXISTS
		(SELECT 1 FROM account a WHERE a.id = w.created_by AND a.seed_set IS NOT NULL) ORDER BY 1`, slugs)
	if err != nil {
		return nil, 0, 0, err
	}
	if len(foreign) > 0 {
		blockers = append(blockers, fmt.Sprintf("%d fashion weeks the seed would overwrite were not made by it: %s", len(foreign), strings.Join(foreign, ", ")))
	}
	sort.Strings(blockers)
	return blockers, seeded, real, nil
}

func queryStrings(ctx context.Context, tx pgx.Tx, sql string, args ...any) ([]string, error) {
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var s string
		if err := rows.Scan(&s); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, rows.Err()
}
