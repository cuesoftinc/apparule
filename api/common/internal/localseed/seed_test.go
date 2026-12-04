package localseed

import (
	"context"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	embeddedpostgres "github.com/fergusstrange/embedded-postgres"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

const demoImages = "../../../../mobile/flutter/assets/seed/dev/demo"

func localEnv() map[string]string {
	return map[string]string{
		"SEED_TARGET": "local", "DATABASE_URL": "postgres://apparule_app:apparule_app@localhost:5432/apparule?sslmode=disable",
		"STORAGE_DRIVER": "s3", "STORAGE_BUCKET": "apparule-local", "STORAGE_PREFIX": "apparule/local",
		"STORAGE_ENDPOINT": "localhost:8333", "STORAGE_ACCESS_KEY": "minioadmin", "STORAGE_SECRET_KEY": "minioadmin",
		"SEED_IMAGES_DIR": "mobile/flutter/assets/seed/dev/demo", "SEED_MEDIA_BASE_URL": "http://192.168.100.30:8333",
	}
}

func fromEnv(m map[string]string) (*Config, error) {
	return FromEnv(func(k string) string { return m[k] })
}

func TestFromEnvAcceptsTheComposeStack(t *testing.T) {
	cfg, err := fromEnv(localEnv())
	if err != nil {
		t.Fatal(err)
	}
	if cfg.MediaBaseURL != "http://192.168.100.30:8333" || !cfg.DetectAccounts {
		t.Fatalf("unexpected config %+v", cfg)
	}
}

func TestFromEnvRefusesAnythingElse(t *testing.T) {
	cases := map[string]func(map[string]string){
		"no target":       func(m map[string]string) { delete(m, "SEED_TARGET") },
		"target staging":  func(m map[string]string) { m["SEED_TARGET"] = "staging" },
		"cloud run":       func(m map[string]string) { m["K_SERVICE"] = "common" },
		"kubernetes":      func(m map[string]string) { m["KUBERNETES_SERVICE_HOST"] = "10.0.0.1" },
		"private db host": func(m map[string]string) { m["DATABASE_URL"] = "postgres://apparule_app:x@10.1.2.3:5432/apparule" },
		"public db host": func(m map[string]string) {
			m["DATABASE_URL"] = "postgres://apparule_app:x@db.example.com:5432/apparule"
		},
		"look-alike host": func(m map[string]string) {
			m["DATABASE_URL"] = "postgres://apparule_app:x@localhost.example.com/apparule"
		},
		"no db host": func(m map[string]string) { m["DATABASE_URL"] = "postgres://apparule_app:x@/apparule" },
		"host override": func(m map[string]string) {
			m["DATABASE_URL"] = "postgres://apparule_app:x@localhost/apparule?host=10.1.2.3"
		},
		"other db name":       func(m map[string]string) { m["DATABASE_URL"] = "postgres://apparule_app:x@localhost/apparule_stg" },
		"other db user":       func(m map[string]string) { m["DATABASE_URL"] = "postgres://postgres:x@localhost/apparule" },
		"not postgres":        func(m map[string]string) { m["DATABASE_URL"] = "mysql://apparule_app:x@localhost/apparule" },
		"gcs driver":          func(m map[string]string) { m["STORAGE_DRIVER"] = "gcs" },
		"remote storage":      func(m map[string]string) { m["STORAGE_ENDPOINT"] = "storage.googleapis.com:443" },
		"public media base":   func(m map[string]string) { m["SEED_MEDIA_BASE_URL"] = "http://cdn.example.com" },
		"https media base":    func(m map[string]string) { m["SEED_MEDIA_BASE_URL"] = "https://192.168.100.30:8333" },
		"missing database":    func(m map[string]string) { delete(m, "DATABASE_URL") },
		"missing images":      func(m map[string]string) { delete(m, "SEED_IMAGES_DIR") },
		"missing storage key": func(m map[string]string) { delete(m, "STORAGE_ACCESS_KEY") },
	}
	for name, mutate := range cases {
		t.Run(name, func(t *testing.T) {
			env := localEnv()
			mutate(env)
			if _, err := fromEnv(env); err == nil {
				t.Fatal("the seed ran against a target that is not the local stack")
			}
		})
	}
}

// memStore is the object store: it holds what Put wrote.
type memStore struct{ objects map[string][]byte }

func (m *memStore) Bucket() string { return "test" }
func (m *memStore) Prefix() string { return "apparule/test" }
func (m *memStore) Put(_ context.Context, k string, d []byte, _ string) error {
	m.objects[k] = d
	return nil
}
func (m *memStore) Get(context.Context, string) ([]byte, error)            { return nil, storage.ErrMissing }
func (m *memStore) Delete(context.Context, string) error                   { return nil }
func (m *memStore) List(context.Context, string) ([]storage.Object, error) { return nil, nil }
func (m *memStore) Copy(context.Context, string, string) error             { return nil }
func (m *memStore) SignedURL(_ context.Context, k string, _ time.Duration) (string, error) {
	return "https://signed.test/" + k, nil
}

// testDB migrates a database as the non-superuser role, so row-level security
// applies to the seed as it does in the stack. TEST_DATABASE_URL (a superuser
// URL) is used when set, else an embedded Postgres.
func testDB(t *testing.T) *repository.DB {
	if testing.Short() {
		t.Skip("integration test")
	}
	ctx := context.Background()
	superURL := os.Getenv("TEST_DATABASE_URL")
	if superURL == "" {
		l, err := net.Listen("tcp", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		port := uint32(l.Addr().(*net.TCPAddr).Port)
		_ = l.Close()
		dir := t.TempDir()
		pg := embeddedpostgres.NewDatabase(embeddedpostgres.DefaultConfig().Port(port).
			RuntimePath(filepath.Join(dir, "run")).DataPath(filepath.Join(dir, "data")).StartTimeout(2 * time.Minute))
		if err := pg.Start(); err != nil {
			t.Fatalf("embedded postgres: %v", err)
		}
		t.Cleanup(func() { _ = pg.Stop() })
		superURL = fmt.Sprintf("postgres://postgres:postgres@127.0.0.1:%d/postgres?sslmode=disable", port)
	}
	name := fmt.Sprintf("apparule_seed_%d", time.Now().UnixNano())
	super, err := pgx.Connect(ctx, superURL)
	if err != nil {
		t.Fatal(err)
	}
	defer super.Close(ctx)
	for _, stmt := range []string{
		`DO $$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'apparule_app') THEN
			CREATE ROLE apparule_app LOGIN PASSWORD 'app' NOSUPERUSER NOBYPASSRLS; END IF; END $$`,
		`CREATE DATABASE ` + name + ` OWNER apparule_app`,
	} {
		if _, err := super.Exec(ctx, stmt); err != nil {
			t.Fatal(err)
		}
	}
	appURL := strings.Replace(superURL, "postgres:postgres@", "apparule_app:app@", 1)
	appURL = appURL[:strings.LastIndex(appURL, "/")+1] + name + "?sslmode=disable"
	pool, err := pgxpool.New(ctx, appURL)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	if err := migrations.Apply(ctx, pool); err != nil {
		t.Fatal(err)
	}
	return &repository.DB{Pool: pool}
}

func count(t *testing.T, db *repository.DB, sql string, args ...any) int {
	t.Helper()
	var n int
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error { return tx.QueryRow(context.Background(), sql, args...).Scan(&n) })
	if err != nil {
		t.Fatal(err)
	}
	return n
}

func TestRunIsIdempotent(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := &memStore{objects: map[string][]byte{}}

	// The account a phone is signed in with: not a seeded one.
	var phone string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		phone, err = repository.CreateAccount(ctx, tx, repository.NewAccount{Email: "phone.user@example.com", Username: "phone.user", DisplayName: "Phone User"})
		return err
	}); err != nil {
		t.Fatal(err)
	}

	o := Options{ImagesDir: demoImages, MediaBaseURL: "http://192.168.100.30:8333", DetectAccounts: true, Now: time.Now, Reachable: func(string) bool { return true }}
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	snapshot := func() []int {
		var out []int
		for _, q := range []string{"account", "designer_profile", "post", "post_media", "post_like", "post_save", "comment", "follow",
			"request", "order_event", "thread_message", "payment", "notification", "measurement_session", "measurement", "consent_record", "payout"} {
			out = append(out, count(t, db, "SELECT count(*) FROM "+q))
		}
		return out
	}
	before := snapshot()
	second, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if after := snapshot(); fmt.Sprint(before) != fmt.Sprint(after) {
		t.Fatalf("a second run changed the row counts: before %v, after %v", before, after)
	}
	if second.Created != (Counts{}) {
		t.Fatalf("a second run created rows: %+v", second.Created)
	}
	if first.Totals != second.Totals {
		t.Fatalf("totals differ between runs: %+v vs %+v", first.Totals, second.Totals)
	}

	c := first.Created
	if c.Designers != len(designers) || c.Posts != len(posts) || c.Orders != 2*len(orders) || c.Sessions != 1 {
		t.Fatalf("first run created %+v", c)
	}
	if n := count(t, db, `SELECT count(DISTINCT currency) FROM post`); n < 4 {
		t.Fatalf("posts use %d currencies, want at least 4", n)
	}
	if n := count(t, db, `SELECT count(DISTINCT currency) FROM request`); n < 3 {
		t.Fatalf("orders use %d currencies, want at least 3", n)
	}
	// The phone's account follows the designers and sees a feed, orders in
	// every seeded state, and a non-empty activity sheet.
	if n := count(t, db, `SELECT count(*) FROM follow WHERE follower_id = $1`, phone); n != len(followedByWalkers) {
		t.Fatalf("phone account follows %d designers, want %d", n, len(followedByWalkers))
	}
	if n := count(t, db, `SELECT count(DISTINCT status) FROM request WHERE customer_account_id = $1`, phone); n != len(orders) {
		t.Fatalf("phone account has %d order states, want %d", n, len(orders))
	}
	if n := count(t, db, `SELECT count(*) FROM notification WHERE account_id = $1`, phone); n == 0 {
		t.Fatal("phone account has no notifications")
	}
	if err := db.AsAccount(ctx, phone, func(tx pgx.Tx) error {
		feed, err := repository.FeedIDs(ctx, tx, phone, 50)
		if err != nil {
			return err
		}
		if len(feed) != len(posts)-1 { // zuri.atelier's post is left for Discover
			t.Errorf("feed has %d posts, want %d", len(feed), len(posts)-1)
		}
		list, err := repository.ListOrders(ctx, tx, phone, "customer", 0, 50)
		if err != nil {
			return err
		}
		if len(list) != len(orders) {
			t.Errorf("order list has %d orders, want %d", len(list), len(orders))
		}
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	// Posts keep their frozen counters: like_count and comment_count match their rows.
	if n := count(t, db, `SELECT count(*) FROM post p WHERE like_count <> (SELECT count(*) FROM post_like l WHERE l.post_id = p.id)
		OR comment_count <> (SELECT count(*) FROM comment c WHERE c.post_id = p.id)`); n != 0 {
		t.Fatalf("%d posts have counters that disagree with their rows", n)
	}
	var avatars int
	for _, k := range []string{"amara.designs", "tunde.o", "maisonbisi", "eniola.stitches", "zuri.atelier"} {
		if _, ok := store.objects[fmt.Sprintf("apparule/test/media/seed/avatars/%s.jpg", k)]; ok {
			avatars++
		}
	}
	if avatars != 5 {
		t.Fatalf("stored %d avatars, want 5", avatars)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE avatar_url LIKE 'http://192.168.100.30:8333/test/%'`); n != 5 {
		t.Fatalf("%d accounts carry a public avatar URL, want 5", n)
	}
	// A store that does not serve avatars leaves them unset, and a later run sets them.
	o.Reachable = func(string) bool { return false }
	skipped, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	if skipped.AvatarsSkipped != 5 || count(t, db, `SELECT count(*) FROM account WHERE avatar_url IS NOT NULL`) != 0 {
		t.Fatalf("unreachable avatars were stored: skipped %d", skipped.AvatarsSkipped)
	}
	o.Reachable = func(string) bool { return true }
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE avatar_url IS NOT NULL`); n != 5 {
		t.Fatalf("%d avatars after the store began serving them, want 5", n)
	}
}

func TestRunWithoutDetectionTouchesOnlyTheTestUser(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	var phone string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		phone, err = repository.CreateAccount(ctx, tx, repository.NewAccount{Email: "phone.user@example.com", Username: "phone.user", DisplayName: "Phone User"})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	o := Options{ImagesDir: demoImages, MediaBaseURL: "http://192.168.100.30:8333", Now: time.Now, Reachable: func(string) bool { return true }}
	if _, err := Run(ctx, db, &memStore{objects: map[string][]byte{}}, o); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM follow WHERE follower_id = $1`, phone) +
		count(t, db, `SELECT count(*) FROM request WHERE customer_account_id = $1`, phone); n != 0 {
		t.Fatalf("detection off, but the phone account got %d rows", n)
	}
}
