package localseed

import (
	"bytes"
	"context"
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"image/jpeg"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	embeddedpostgres "github.com/fergusstrange/embedded-postgres"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

func localEnv() map[string]string {
	return map[string]string{
		"SEED_TARGET": "local", "DATABASE_URL": "postgres://apparule_app:apparule_app@localhost:5432/apparule?sslmode=disable",
		"STORAGE_DRIVER": "s3", "STORAGE_BUCKET": "apparule-local", "STORAGE_PREFIX": "apparule/local",
		"STORAGE_ENDPOINT": "localhost:8333", "STORAGE_ACCESS_KEY": "minioadmin", "STORAGE_SECRET_KEY": "minioadmin",
		"SEED_IMAGES_DIR": "dev/seed/images", "SEED_MEDIA_BASE_URL": "http://192.168.100.30:8333",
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

func newStore() *memStore { return &memStore{objects: map[string][]byte{}} }

func (m *memStore) Bucket() string { return "test" }
func (m *memStore) Prefix() string { return "apparule/test" }
func (m *memStore) Put(_ context.Context, k string, d []byte, _ string) error {
	m.objects[k] = d
	return nil
}
func (m *memStore) Get(context.Context, string) ([]byte, error) { return nil, storage.ErrMissing }
func (m *memStore) Delete(_ context.Context, k string) error {
	delete(m.objects, k)
	return nil
}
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
	if strings.HasSuffix(strings.SplitN(superURL, "?", 2)[0], "/apparule") {
		t.Fatal("TEST_DATABASE_URL names the local stack's apparule database: tests never write there")
	}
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
	t.Cleanup(func() {
		pool.Close()
		if os.Getenv("TEST_DATABASE_URL") != "" {
			if c, err := pgx.Connect(ctx, superURL); err == nil {
				_, _ = c.Exec(ctx, `DROP DATABASE IF EXISTS `+name+` WITH (FORCE)`)
				_ = c.Close(ctx)
			}
		}
	})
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

// writeImages makes a small JPEG for every photograph the spec names, except
// the posts in skip, so the tests need no real pictures.
func writeImages(t *testing.T, spec *Spec, skip ...string) string {
	t.Helper()
	dir := t.TempDir()
	for _, sub := range []string{"posts", "avatars"} {
		if err := os.MkdirAll(filepath.Join(dir, sub), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	skipped := map[string]bool{}
	for _, k := range skip {
		skipped[k] = true
	}
	write := func(rel string, w, h int) {
		img := image.NewRGBA(image.Rect(0, 0, w, h))
		draw.Draw(img, img.Bounds(), &image.Uniform{color.RGBA{uint8(len(rel) * 7), 90, 140, 255}}, image.Point{}, draw.Src)
		var buf bytes.Buffer
		if err := jpeg.Encode(&buf, img, nil); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, rel), buf.Bytes(), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for _, p := range spec.Posts {
		if p.Seedable() && !skipped[p.Key] {
			write(postFile(p.Key), 32, 40)
		}
	}
	for _, a := range spec.Accounts {
		write(avatarFile(a.Username), 16, 16)
	}
	return dir
}

// want is what a full run of the spec should hold, counted from the spec itself.
type want struct{ posts, comments, likes, saves, follows, orders, measurements int }

func expected(spec *Spec, skipped map[string]bool) want {
	var w want
	seeded := map[string]*SpecPost{}
	for i, p := range spec.Posts {
		if p.Seedable() && !skipped[p.Key] {
			seeded[p.Key] = &spec.Posts[i]
			w.posts++
			w.comments += len(p.Comments)
		}
	}
	for _, l := range spec.Likes {
		if p := seeded[l.Post]; p != nil {
			set := map[string]bool{}
			for _, u := range l.Likers {
				if u != *p.Designer {
					set[u] = true
				}
			}
			w.likes += len(set)
		}
	}
	for _, s := range spec.Saves {
		for _, k := range s.Posts {
			if seeded[k] != nil {
				w.saves++
			}
		}
	}
	w.follows = len(spec.Follows)
	for _, o := range spec.Orders {
		if seeded[o.Post] != nil {
			w.orders++
		}
	}
	for _, m := range spec.Measurements {
		w.measurements += len(m.Values)
	}
	return w
}

func addAccount(t *testing.T, db *repository.DB, mail, username string) string {
	t.Helper()
	ctx := context.Background()
	var id string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		id, err = repository.CreateAccount(ctx, tx, repository.NewAccount{Email: mail, Username: username, DisplayName: username})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	return id
}

func options(dir string, detect bool) Options {
	return Options{ImagesDir: dir, MediaBaseURL: "http://192.168.100.30:8333", DetectAccounts: detect, Now: time.Now}
}

func TestRunIsIdempotent(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	// The account a phone is signed in with: not a seeded one.
	phone := addAccount(t, db, "phone.user@example.com", "phone.user")

	o := options(writeImages(t, spec), true)
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}
	snapshot := func() []int {
		var out []int
		for _, q := range []string{"account", "designer_profile", "post", "post_media", "post_like", "post_save", "comment", "follow",
			"request", "order_event", "thread_message", "payment", "notification", "measurement_session", "measurement", "consent_record", "payout", "workspace"} {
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
	if second.Created != (Counts{}) || second.Retired != (Retired{}) {
		t.Fatalf("a second run created or retired rows: %+v %+v", second.Created, second.Retired)
	}
	if first.Totals != second.Totals {
		t.Fatalf("totals differ between runs: %+v vs %+v", first.Totals, second.Totals)
	}

	w := expected(spec, nil)
	walkers := 2 // the test user and the phone's account
	c := first.Created
	exp := Counts{
		Accounts: len(spec.Accounts) + 1, Designers: 15, Posts: 107, PostImages: 107, Comments: w.comments,
		Likes: w.likes + walkers*len(walkerLikes), Saves: w.saves + walkers*len(walkerSaves), Follows: w.follows + walkers*len(walkerFollows),
		Orders: w.orders + walkers*len(walkerOrderStatuses), Sessions: len(spec.Measurements) + walkers,
		Measurements: w.measurements + walkers*len(walkerMeasures),
		// The safety and feed glue: every account has a band, the named blocks, reposts and reports exist.
		AgeBands: len(spec.Accounts) + 1 + 1, Blocks: len(glueBlocks), Reposts: len(glueReposts), Tags: len(glueTags) + walkers*len(glueWalkerTags), Reports: len(glueReports) + 1,
	}
	if c.Notifications == 0 || c.Messages == 0 {
		t.Fatalf("first run wrote no notifications or order messages: %+v", c)
	}
	lines := 0
	for _, sc := range seedChats {
		lines += len(sc.Lines)
	}
	if c.Conversations != walkers*len(seedChats) || c.ChatMessages != walkers*lines {
		t.Fatalf("first run wrote %d conversations and %d chat messages; want %d and %d", c.Conversations, c.ChatMessages,
			walkers*len(seedChats), walkers*lines)
	}
	c.Notifications, c.Messages, c.Conversations, c.ChatMessages = 0, 0, 0, 0
	if c != exp {
		t.Fatalf("first run created %+v, want %+v", c, exp)
	}
	if w.posts != 107 || len(spec.Accounts) != 40 || len(spec.Orders) != 24 {
		t.Fatalf("spec holds %d posts, %d accounts, %d orders", w.posts, len(spec.Accounts), len(spec.Orders))
	}

	// Posts are priced in each designer's currency, in the currency's own minor units.
	currencies := map[string]bool{}
	for _, p := range spec.Posts {
		if p.Seedable() {
			currencies[*p.Currency] = true
		}
	}
	if n := count(t, db, `SELECT count(DISTINCT currency) FROM post`); n != len(currencies) || n != 11 {
		t.Fatalf("posts use %d currencies, want %d", n, len(currencies))
	}
	for _, check := range []struct {
		key, cur string
		minor    int64
	}{{"aiko-haori", "JPY", 0}, {"jiwoo-coach-jacket", "KRW", 0}, {"awa-grand-boubou", "XOF", 0}, {"noor-evening-abaya", "AED", 0}} {
		var p *SpecPost
		for i := range spec.Posts {
			if spec.Posts[i].Key == check.key {
				p = &spec.Posts[i]
			}
		}
		if p == nil || p.PriceMinor == nil {
			t.Fatalf("post %s is not priced in the spec", check.key)
		}
		if n := count(t, db, `SELECT count(*) FROM post WHERE id = $1 AND currency = $2 AND base_price_cents = $3`,
			seedID("post", check.key), check.cur, *p.PriceMinor); n != 1 {
			t.Fatalf("post %s is not stored as %d %s", check.key, *p.PriceMinor, check.cur)
		}
	}
	if n := count(t, db, `SELECT count(*) FROM post WHERE base_price_cents IS NULL`); n == 0 {
		t.Fatal("no post is priced on request")
	}
	// Orders cover every state, in more than one currency, through both payment providers.
	if n := count(t, db, `SELECT count(DISTINCT status) FROM request`); n != 10 {
		t.Fatalf("orders cover %d states, want 10", n)
	}
	if n := count(t, db, `SELECT count(DISTINCT currency) FROM request`); n < 8 {
		t.Fatalf("orders use %d currencies, want at least 8", n)
	}
	if n := count(t, db, `SELECT count(*) FROM payment WHERE (currency IN ('GBP', 'EUR', 'AED', 'KRW', 'JPY')) <> (provider = 'stripe')`); n != 0 {
		t.Fatalf("%d payments use the wrong provider for their currency", n)
	}
	if n := count(t, db, `SELECT count(*) FROM payment WHERE provider = 'stripe'`); n == 0 {
		t.Fatal("no payment goes through stripe")
	}
	if n := count(t, db, `SELECT count(*) FROM payment p JOIN request r ON r.id = p.request_id WHERE p.currency <> r.currency`); n != 0 {
		t.Fatalf("%d payments are in another currency than their order", n)
	}
	for _, status := range []string{"refunded", "released", "held"} {
		if n := count(t, db, `SELECT count(*) FROM payment WHERE state = $1`, status); n == 0 {
			t.Fatalf("no payment is %s", status)
		}
	}
	// Each shopper's order carries that shopper's own measurements, and each shopper has a complete vault.
	if n := count(t, db, `SELECT count(*) FROM request r WHERE r.customer_account_id IN (SELECT id FROM account WHERE email LIKE '%@apparule.test')
		AND jsonb_array_length(r.snapshot->'measurements') NOT IN (14, 18, 6)`); n != 0 {
		t.Fatalf("%d orders hold a snapshot with an unexpected number of measurements", n)
	}
	for _, m := range spec.Measurements {
		var acc string
		for _, a := range spec.Accounts {
			if a.Username == m.Account {
				acc = a.Email
			}
		}
		if n := count(t, db, `SELECT count(*) FROM measurement x JOIN measurement_session s ON s.id = x.session_id
			JOIN customer c ON c.id = s.customer_id JOIN account a ON a.id = c.account_id
			WHERE a.email = $1 AND s.template = $2 AND s.status = 'complete' AND s.input_height_cm = $3`, acc, m.Template, m.HeightCM); n != len(m.Values) {
			t.Fatalf("%s holds %d %s measurements, want %d", m.Account, n, m.Template, len(m.Values))
		}
		if n := count(t, db, `SELECT count(*) FROM consent_record c JOIN account a ON a.id = c.account_id WHERE a.email = $1`, acc); n != 2 {
			t.Fatalf("%s has %d consent records, want 2", m.Account, n)
		}
	}
	// The phone's account follows the walker's designers and sees a feed, orders in
	// every seeded state, and a non-empty activity sheet.
	if n := count(t, db, `SELECT count(*) FROM follow WHERE follower_id = $1`, phone); n != len(walkerFollows) {
		t.Fatalf("phone account follows %d designers, want %d", n, len(walkerFollows))
	}
	if n := count(t, db, `SELECT count(DISTINCT status) FROM request WHERE customer_account_id = $1`, phone); n != len(walkerOrderStatuses) {
		t.Fatalf("phone account has %d order states, want %d", n, len(walkerOrderStatuses))
	}
	if n := count(t, db, `SELECT count(*) FROM notification WHERE account_id = $1`, phone); n == 0 {
		t.Fatal("phone account has no notifications")
	}
	checkInbox(t, db, store, phone)
	followed := map[string]bool{}
	for _, d := range walkerFollows {
		followed[d] = true
	}
	inFeed := 0
	for _, p := range spec.Posts {
		if p.Seedable() && followed[*p.Designer] {
			inFeed++
		}
	}
	if err := db.AsAccount(ctx, phone, func(tx pgx.Tx) error {
		feed, err := repository.FeedIDs(ctx, tx, phone, 500)
		if err != nil {
			return err
		}
		if len(feed) != inFeed {
			t.Errorf("feed has %d posts, want %d", len(feed), inFeed)
		}
		list, err := repository.ListOrders(ctx, tx, phone, "customer", 0, 50)
		if err != nil {
			return err
		}
		if len(list) != len(walkerOrderStatuses) {
			t.Errorf("order list has %d orders, want %d", len(list), len(walkerOrderStatuses))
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
	// Comments carry likes that match their rows, replies sit under a top-level comment of the same post, and every look has reposts and shares.
	if n := count(t, db, `SELECT count(*) FROM comment c WHERE like_count < 1 OR like_count <> (SELECT count(*) FROM comment_like l WHERE l.comment_id = c.id)`); n != 0 {
		t.Fatalf("%d comments have no likes or a like count that disagrees with its rows", n)
	}
	if n := count(t, db, `SELECT count(*) FROM comment c JOIN comment p ON p.id = c.parent_id WHERE p.parent_id IS NOT NULL OR p.post_id <> c.post_id`); n != 0 {
		t.Fatalf("%d replies are not under a top-level comment of their post", n)
	}
	if n := count(t, db, `SELECT count(*) FROM comment WHERE parent_id IS NOT NULL`); n < 40 {
		t.Fatalf("%d replies seeded, want at least 40", n)
	}
	if n := count(t, db, `SELECT count(*) FROM post WHERE kind = 'image' AND like_count >= 8 AND (repost_count < 1 OR share_count < 1)`); n != 0 {
		t.Fatalf("%d liked posts have no reposts or shares", n)
	}
	// Every post has one stored picture and a row that points at it.
	if n := count(t, db, `SELECT count(*) FROM post p WHERE (SELECT count(*) FROM post_media m WHERE m.post_id = p.id) <> 1`); n != 0 {
		t.Fatalf("%d posts do not have exactly one picture", n)
	}
	var avatars, pictures int
	for k := range store.objects {
		switch {
		case strings.HasPrefix(k, "apparule/test/media/seed/avatars/"):
			avatars++
		case strings.HasSuffix(k, "/0.jpg"):
			pictures++
		}
	}
	// The 40 cast members and the walker, who wears one of their faces.
	if avatars != 41 || pictures != 107 {
		t.Fatalf("stored %d avatars and %d post pictures, want 41 and 107", avatars, pictures)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE avatar_url LIKE 'apparule/test/media/seed/avatars/%.jpg'`); n != 41 {
		t.Fatalf("%d accounts carry an avatar object key, want 41", n)
	}
	// An earlier seed spelled the amount in a quote note another way: a rerun rewrites that row, never adds a second.
	quotes := count(t, db, `SELECT count(*) FROM notification WHERE kind = 'quote'`)
	if quotes == 0 {
		t.Fatal("the seed wrote no quote notes")
	}
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE notification SET text = regexp_replace(text, ' — .*$', ' — KSh 12,000') WHERE kind = 'quote'`)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM notification WHERE kind = 'quote'`); n != quotes {
		t.Fatalf("a rerun left %d quote notes, want %d", n, quotes)
	}
	if n := count(t, db, `SELECT count(*) FROM notification WHERE kind = 'quote' AND text LIKE '% — KSh 12,000'`); n != 0 {
		t.Fatalf("%d quote notes kept the earlier spelling", n)
	}
	// Accounts an earlier run left bare, and an earlier public URL, get the key on a rerun.
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET avatar_url = CASE WHEN username LIKE 'a%' THEN NULL ELSE 'http://192.168.100.30:8333/test/old.jpg' END WHERE avatar_url IS NOT NULL`)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE avatar_url LIKE 'apparule/test/media/seed/avatars/%.jpg'`); n != 41 {
		t.Fatalf("%d avatar keys after a rerun, want 41", n)
	}
}

func TestRunWithoutDetectionTouchesOnlyTheTestUser(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	phone := addAccount(t, db, "phone.user@example.com", "phone.user")
	if _, err := Run(ctx, db, newStore(), options(writeImages(t, spec), false)); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM follow WHERE follower_id = $1`, phone) +
		count(t, db, `SELECT count(*) FROM request WHERE customer_account_id = $1`, phone); n != 0 {
		t.Fatalf("detection off, but the phone account got %d rows", n)
	}
}

func TestRunSkipsPostsWithoutAPhotograph(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	// A post with an order, and a post with saves and comments; neither is one of the walker's picks.
	picked := map[string]bool{}
	for _, k := range append(append([]string{}, walkerLikes...), walkerSaves...) {
		picked[k] = true
	}
	var missing []string
	for _, o := range spec.Orders {
		if !picked[o.Post] {
			missing = append(missing, o.Post)
			break
		}
	}
	for _, p := range spec.Saves[0].Posts {
		if !picked[p] && p != missing[0] {
			missing = append(missing, p)
			break
		}
	}
	if len(missing) != 2 {
		t.Fatal("no post to leave out")
	}
	res, err := Run(ctx, db, newStore(), options(writeImages(t, spec, missing...), false))
	if err != nil {
		t.Fatal(err)
	}
	if len(res.PostsSkipped) != 2 || res.Created.Posts != 105 {
		t.Fatalf("skipped %v and created %d posts, want 2 and 105", res.PostsSkipped, res.Created.Posts)
	}
	w := expected(spec, map[string]bool{missing[0]: true, missing[1]: true})
	if res.Created.Comments != w.comments || res.Created.Orders != w.orders+len(walkerOrderStatuses) ||
		res.Created.Saves != w.saves+len(walkerSaves) || res.Created.Likes != w.likes+len(walkerLikes) {
		t.Fatalf("a skipped post left rows behind or took others with it: %+v, want %+v", res.Created, w)
	}
	for _, k := range missing {
		if n := count(t, db, `SELECT count(*) FROM post WHERE id = $1`, seedID("post", k)); n != 0 {
			t.Fatalf("post %s was written without a photograph", k)
		}
	}
	// With no photographs at all the run stops, since the folder is wrong.
	if _, err := Run(ctx, db, newStore(), options(t.TempDir(), false)); err == nil {
		t.Fatal("a run with no photographs did not fail")
	}
}

// legacy writes the rows the earlier seed made for one designer, one post, one
// order from the given customer, its payment, payout, thread message and
// notification, and the post's picture in the store.
func legacy(t *testing.T, db *repository.DB, store *memStore, customer string) (designerAccount, post, request string) {
	t.Helper()
	ctx := context.Background()
	designerAccount = addAccount(t, db, email("amara.designs"), "amara.designs")
	post = seedID("post", "ankara-skirt")
	key := fmt.Sprintf("apparule/test/media/%s/0.jpg", post)
	store.objects[key] = []byte("old")
	store.objects["apparule/test/media/seed/avatars/amara.designs.jpg"] = []byte("old")
	price := int64(4_500_000)
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		did, err := repository.EnableDesigner(ctx, tx, designerAccount, "Amara Designs", "Old seed.")
		if err != nil {
			return err
		}
		if _, err := repository.InsertPost(ctx, tx, repository.NewPost{ID: post, DesignerID: did, Caption: "Ankara maxi skirt", BasePriceCents: &price, Currency: "NGN", TurnaroundDays: 14},
			[]repository.NewPostMedia{{Key: key, AltText: "skirt", Width: 10, Height: 10}}); err != nil {
			return err
		}
		request, err = repository.InsertOrder(ctx, tx, repository.NewOrder{PostID: post, PostCaption: "Ankara maxi skirt", PostThumbKey: key, CustomerAccountID: customer,
			DesignerID: did, DesignerAccountID: designerAccount, Notes: "old", BudgetCents: &price,
			Delivery: model.Delivery{RecipientName: "Old", Phone: "1", Line1: "1", City: "Lagos", State: "Lagos", Country: "NG"}, Snapshot: model.SnapshotValues{Method: "manual"}, Currency: "NGN"})
		if err != nil {
			return err
		}
		if _, err := tx.Exec(ctx, `UPDATE request SET snapshot_id = $2 WHERE id = $1`, request, seedID("order", customer, "quoted")); err != nil {
			return err
		}
		if _, err := repository.StartPayment(ctx, tx, request, "legacy_ref", "NGN", price); err != nil {
			return err
		}
		if err := repository.UpsertPayout(ctx, tx, request, did, "NGN", "pending", price, nil); err != nil {
			return err
		}
		if _, _, err := repository.InsertMessage(ctx, tx, repository.NewThreadMessage{RequestID: request, AuthorAccountID: customer, Body: "old message"}); err != nil {
			return err
		}
		_, _, err = repository.InsertNotification(ctx, tx, repository.NewNotification{AccountID: customer, Kind: "quote", PayloadRef: request, Text: "old quote"})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	return designerAccount, post, request
}

func TestRunRemovesTheEarlierSeedAndNothingElse(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	phone := addAccount(t, db, "phone.user@example.com", "phone.user")
	legacy(t, db, store, phone)
	var bystander string
	// A real designer with a post, which the seed must not touch.
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		bystander = ""
		id, err := repository.CreateAccount(ctx, tx, repository.NewAccount{Email: "real.designer@example.com", Username: "real.designer", DisplayName: "Real"})
		if err != nil {
			return err
		}
		bystander = id
		did, err := repository.EnableDesigner(ctx, tx, id, "Real", "Mine.")
		if err != nil {
			return err
		}
		_, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: did, Caption: "Real post", TurnaroundDays: 5},
			[]repository.NewPostMedia{{Key: "apparule/test/media/real/0.jpg", AltText: "x", Width: 1, Height: 1}})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	store.objects["apparule/test/media/real/0.jpg"] = []byte("mine")

	res, err := Run(ctx, db, store, options(writeImages(t, spec), true))
	if err != nil {
		t.Fatal(err)
	}
	if res.Retired != (Retired{Accounts: 1, Posts: 1, Orders: 1}) {
		t.Fatalf("retired %+v", res.Retired)
	}
	for q, what := range map[string]string{
		`SELECT count(*) FROM account WHERE username = 'amara.designs'`:              "account",
		`SELECT count(*) FROM designer_profile WHERE display_name = 'Amara Designs'`: "designer profile",
		`SELECT count(*) FROM post WHERE caption = 'Ankara maxi skirt'`:              "post",
		`SELECT count(*) FROM request WHERE notes = 'old'`:                           "order",
		`SELECT count(*) FROM payment WHERE reference = 'legacy_ref'`:                "payment",
		`SELECT count(*) FROM payment_attempt WHERE reference = 'legacy_ref'`:        "payment attempt",
		`SELECT count(*) FROM thread_message WHERE body = 'old message'`:             "thread message",
		`SELECT count(*) FROM notification WHERE text = 'old quote'`:                 "notification",
		`SELECT count(*) FROM workspace WHERE name = 'amara.designs'`:                "workspace",
		`SELECT count(*) FROM customer WHERE display_name = 'amara.designs'`:         "customer",
	} {
		if n := count(t, db, q); n != 0 {
			t.Errorf("the earlier seed's %s is still there", what)
		}
	}
	for k := range store.objects {
		if strings.Contains(k, "amara.designs") || strings.Contains(k, seedID("post", "ankara-skirt")) {
			t.Errorf("the earlier seed's object %s is still stored", k)
		}
	}
	if string(store.objects["apparule/test/media/real/0.jpg"]) != "mine" {
		t.Error("an object the seed did not make was removed")
	}
	if count(t, db, `SELECT count(*) FROM post WHERE caption = 'Real post'`) != 1 ||
		count(t, db, `SELECT count(*) FROM account WHERE id = $1`, bystander) != 1 ||
		count(t, db, `SELECT count(*) FROM account WHERE id = $1`, phone) != 1 {
		t.Error("a row the seed did not make was removed")
	}
}

func TestRunStopsOnAnOrderTheSeedDidNotWrite(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	phone := addAccount(t, db, "phone.user@example.com", "phone.user")
	_, _, request := legacy(t, db, store, phone)
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE request SET snapshot_id = gen_random_uuid() WHERE id = $1`, request)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if _, err := Run(ctx, db, store, options(writeImages(t, spec), true)); err == nil || !strings.Contains(err.Error(), "did not write") {
		t.Fatalf("run did not stop on a real order: %v", err)
	}
	if count(t, db, `SELECT count(*) FROM request WHERE id = $1`, request) != 1 || count(t, db, `SELECT count(*) FROM account WHERE username = 'amara.designs'`) != 1 {
		t.Fatal("a failed run removed rows")
	}
}

func TestQuoteNotesWriteSharedSymbolsApart(t *testing.T) {
	usd, cad, gbp := "USD", "CAD", "GBP"
	r := &run{posts: map[string]*postState{"a": {spec: &SpecPost{Currency: &usd}}, "b": {spec: &SpecPost{Currency: &cad}}, "c": {spec: &SpecPost{Currency: &gbp}}}}
	quoted := func(posts ...string) []SpecOrder {
		var out []SpecOrder
		for _, p := range posts {
			out = append(out, SpecOrder{Post: p, Status: "quoted"})
		}
		return out
	}
	for _, c := range []struct {
		orders []SpecOrder
		want   bool
	}{
		{quoted("a", "b"), true}, {quoted("a", "c"), false}, {quoted("a", "a"), false},
		{append(quoted("a"), SpecOrder{Post: "b", Status: "paid"}), false}, {nil, false},
	} {
		if got := r.amountsClash(c.orders); got != c.want {
			t.Errorf("amountsClash(%v) = %v, want %v", c.orders, got, c.want)
		}
	}
	if got := quoteText("Ada", "7", 8_500, "USD", true); got != "Ada quoted your request #7 — US$85" {
		t.Errorf("qualified USD note: %q", got)
	}
	if got := quoteText("Ada", "8", 12_000, "CAD", true); got != "Ada quoted your request #8 — CA$120" {
		t.Errorf("qualified CAD note: %q", got)
	}
	if got := quoteText("Ada", "9", 8_500, "USD", false); got != "Ada quoted your request #9 — $85" {
		t.Errorf("plain USD note: %q", got)
	}
}

// checkInbox reads the phone account's Inbox through the service, as the app
// does, and checks the sample world is one consistent set of threads.
func checkInbox(t *testing.T, db *repository.DB, store storage.Store, phone string) {
	t.Helper()
	ctx := context.Background()
	s := &service.Services{DB: db, Store: store, Now: time.Now}
	var p *repository.Principal
	if err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) { p, err = repository.LoadPrincipal(ctx, tx, phone); return err }); err != nil {
		t.Fatal(err)
	}
	primary, err := s.Inbox(ctx, p, "primary", "", 100)
	if err != nil {
		t.Fatal(err)
	}
	var chats, orders int
	titles := map[string]bool{}
	for _, row := range primary.Items {
		if titles[row.Kind+row.Title] && row.Kind != "order" {
			t.Errorf("two rows for %s %q", row.Kind, row.Title)
		}
		titles[row.Kind+row.Title] = true
		switch row.Kind {
		case "order":
			orders++
			if row.Order == nil || row.Order.OrderNumber == "" || row.Order.StatusLabel == "" {
				t.Errorf("an order row without its card: %+v", row)
			}
		default:
			chats++
			if row.Order != nil {
				t.Errorf("an order card on a %s conversation", row.Kind)
			}
		}
	}
	if chats != 4 || orders != len(walkerOrderStatuses) {
		t.Fatalf("Primary holds %d conversations and %d order threads, want 4 and %d", chats, orders, len(walkerOrderStatuses))
	}
	for _, want := range []string{"directObiageli Nnamdi", "directMarcus Bellamy", "groupAtelier Fans", "groupLagos Fashion Week Crew"} {
		if !titles[want] {
			t.Errorf("Primary has no %s: %v", want, titles)
		}
	}
	requests, err := s.Inbox(ctx, p, "requests", "", 100)
	if err != nil || len(requests.Items) != 2 {
		t.Fatalf("requests: %v %+v", err, requests)
	}
	for _, row := range requests.Items {
		if row.Kind != "direct" || row.LastMessage == nil || row.Unread != 1 {
			t.Errorf("a request row: %+v", row)
		}
	}
	unread, err := s.InboxUnread(ctx, p)
	if err != nil || unread.Requests != 2 || unread.Primary < 2 {
		t.Fatalf("unread: %v %+v", err, unread)
	}
	for _, row := range primary.Items {
		if row.Kind == "order" {
			continue
		}
		msgs, err := s.ListMessages(ctx, p, row.ID, "", "", 100)
		if err != nil || len(msgs.Items) == 0 {
			t.Fatalf("messages of %s: %v", row.Title, err)
		}
		members, err := s.Conversation(ctx, p, row.ID)
		if err != nil {
			t.Fatal(err)
		}
		in := map[string]bool{}
		for _, m := range members.Members {
			in[m.Account.ID] = true
		}
		// Newest first: each message is no newer than the one before it, and from a member.
		for i, m := range msgs.Items {
			if i > 0 && m.CreatedAt.After(msgs.Items[i-1].CreatedAt) {
				t.Errorf("%s is not chronological", row.Title)
			}
			if (m.Kind == "system") != (m.Sender == nil) || (m.Sender != nil && !in[m.Sender.ID]) {
				t.Errorf("%s: message %q from a non-member or a system line with a sender", row.Title, deref(m.Body))
			}
			if m.Kind == "shared_post" && (m.SharedRef == nil || m.SharedRef.Available == nil || !*m.SharedRef.Available) {
				t.Errorf("%s: a shared look that is not available", row.Title)
			}
		}
		if row.Title == "Obiageli Nnamdi" && row.Unread != 2 {
			t.Errorf("Obiageli Nnamdi has %d unread, want 2", row.Unread)
		}
		if row.Title == "Marcus Bellamy" && (msgs.Items[len(msgs.Items)-1].Kind != "shared_post" || row.Unread != 0) {
			t.Errorf("Marcus Bellamy opens with a shared look and is read: %+v", row)
		}
	}
	// Text is unique to a thread: no line repeats across one account's chats.
	var dup int
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM (SELECT m.body FROM message m
			JOIN conversation_member cm ON cm.conversation_id = m.conversation_id AND cm.account_id = $1
			WHERE m.kind = 'text' GROUP BY m.body HAVING count(DISTINCT m.conversation_id) > 1) d`, phone).Scan(&dup)
	}); err != nil || dup != 0 {
		t.Errorf("a line repeats across chats: %d %v", dup, err)
	}
}

func TestRunWritesEveryProfile(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	addAccount(t, db, "walkiphone9@"+EmailDomain, "walkiphone9")
	if _, err := Run(ctx, db, newStore(), options(writeImages(t, spec), false)); err != nil {
		t.Fatal(err)
	}
	for _, a := range spec.Accounts {
		var bio string
		var avatar, city *string
		err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT bio, avatar_url, profile_location->>'city' FROM account WHERE username = $1`, a.Username).Scan(&bio, &avatar, &city)
		})
		if err != nil {
			t.Fatalf("%s: %v", a.Username, err)
		}
		if bio != a.Bio || bio == "" || avatar == nil || city == nil || *city != a.Location.City {
			t.Fatalf("%s: bio %q avatar %v city %v, want bio %q, an avatar and %s", a.Username, bio, avatar, city, a.Bio, a.Location.City)
		}
		if a.Kind == "designer" {
			var dbio string
			if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
				return tx.QueryRow(ctx, `SELECT d.bio FROM designer_profile d JOIN account a ON a.id = d.account_id WHERE a.username = $1`, a.Username).Scan(&dbio)
			}); err != nil || dbio != a.Bio {
				t.Fatalf("%s: designer bio %q (%v), want the account bio %q", a.Username, dbio, err, a.Bio)
			}
		}
	}
	face := ""
	for _, a := range spec.Accounts {
		if a.Username == walker.FaceOf {
			face = a.Bio
		}
	}
	for _, id := range []string{walker.Username, "walkiphone9"} {
		var bio string
		var avatar *string
		if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT bio, avatar_url FROM account WHERE username = $1`, id).Scan(&bio, &avatar)
		}); err != nil {
			t.Fatal(err)
		}
		if bio != face || avatar == nil {
			t.Fatalf("%s wears bio %q avatar %v, want the face of %s", id, bio, avatar, walker.FaceOf)
		}
	}
	// A Reel is not a grid post: the header count equals the grid behind it.
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE post SET kind = 'reel', duration_ms = 5000 WHERE id =
			(SELECT p.id FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
			 WHERE a.username = 'maisonadaora' LIMIT 1)`)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	for _, a := range spec.Accounts {
		if a.Kind != "designer" {
			continue
		}
		var header, grid int
		if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			d, err := repository.DesignerByUsername(ctx, tx, a.Username)
			if err != nil {
				return err
			}
			header = d.PostsCount
			posts, err := repository.PostsByDesigner(ctx, tx, d.AccountID, d.ID, 0, 100, nil)
			grid = len(posts)
			return err
		}); err != nil {
			t.Fatal(err)
		}
		if header != grid || grid == 0 {
			t.Fatalf("%s: header counts %d posts, the grid holds %d", a.Username, header, grid)
		}
	}
	cast := map[string]bool{}
	for _, a := range spec.Accounts {
		cast[a.Username] = true
	}
	for _, c := range seedChats {
		people := append([]string{c.Owner}, c.Members...)
		for _, l := range c.Lines {
			people = append(people, l.From)
		}
		for _, u := range people {
			if u != "" && u != walkerSender && !cast[u] {
				t.Fatalf("chat %s names %s, who is not in the C47 cast", c.Key, u)
			}
		}
	}
}
