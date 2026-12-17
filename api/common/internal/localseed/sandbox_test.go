package localseed

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

// ── The guard ───────────────────────────────────────────────────────────

func sandboxEnv() map[string]string {
	return map[string]string{
		"SEED_TARGET": "sandbox", "SEED_GCP_PROJECT": SandboxProject, "SEED_IMAGES_DIR": "dev/seed/images",
		"DATABASE_URL":   "postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com:12345/apparule?sslmode=require",
		"STORAGE_DRIVER": "gcs", "STORAGE_BUCKET": SandboxBucket, "STORAGE_PREFIX": SandboxPrefix,
	}
}

// The staging service connects as the apparule role, so the seed must accept the URL Doppler holds.
func TestSandboxFromEnvAcceptsTheStagingServiceRole(t *testing.T) {
	env := sandboxEnv()
	env["DATABASE_URL"] = strings.Replace(env["DATABASE_URL"], "cuesoft:x@", "apparule:x@", 1)
	if _, err := fromEnv(env); err != nil {
		t.Fatalf("the staging role was refused: %v", err)
	}
	env["DATABASE_URL"] = strings.Replace(env["DATABASE_URL"], "apparule:x@", "someone:x@", 1)
	if _, err := fromEnv(env); err == nil {
		t.Fatal("an unknown database role was accepted")
	}
}

func TestSandboxFromEnvPlansByDefault(t *testing.T) {
	cfg, err := fromEnv(sandboxEnv())
	if err != nil {
		t.Fatal(err)
	}
	if cfg.Target != TargetSandbox || cfg.Mode != ModeDryRun || cfg.Action != ActionLoad || cfg.DetectAccounts || cfg.ReelsDir != "" {
		t.Fatalf("unexpected config %+v", cfg)
	}
}

func TestSandboxFromEnvWritesOnlyWithTheTypedConfirmation(t *testing.T) {
	env := sandboxEnv()
	env["SEED_MODE"] = "write"
	for _, confirm := range []string{"", "sandbox", "yes", strings.ToUpper(SandboxConfirm), SandboxConfirm + " "} {
		env["SEED_CONFIRM"] = confirm
		if _, err := fromEnv(env); err == nil {
			t.Fatalf("a write was accepted with SEED_CONFIRM=%q", confirm)
		}
	}
	env["SEED_CONFIRM"] = SandboxConfirm
	cfg, err := fromEnv(env)
	if err != nil || cfg.Mode != ModeWrite {
		t.Fatalf("the typed confirmation was refused: %v %+v", err, cfg)
	}
	env["SEED_ACTION"] = "remove"
	delete(env, "SEED_IMAGES_DIR")
	if cfg, err := fromEnv(env); err != nil || cfg.Action != ActionRemove {
		t.Fatalf("a removal needs no photographs: %v", err)
	}
}

func TestSandboxFromEnvRefusesAnythingElse(t *testing.T) {
	db := func(raw string) func(map[string]string) { return func(m map[string]string) { m["DATABASE_URL"] = raw } }
	cases := map[string]func(map[string]string){
		// Production, by every name it has.
		"production project":        func(m map[string]string) { m["SEED_GCP_PROJECT"] = "apparule-website" },
		"no project":                func(m map[string]string) { delete(m, "SEED_GCP_PROJECT") },
		"production adc project":    func(m map[string]string) { m["GOOGLE_CLOUD_PROJECT"] = "apparule-website" },
		"other adc project":         func(m map[string]string) { m["CLOUDSDK_CORE_PROJECT"] = "cuesoft-website" },
		"production bucket":         func(m map[string]string) { m["STORAGE_BUCKET"] = "apparule-website.firebasestorage.app" },
		"production prefix":         func(m map[string]string) { m["STORAGE_PREFIX"] = "apparule/prd" },
		"production site":           func(m map[string]string) { m["WEB_URL"] = "https://apparule.com" },
		"production api":            func(m map[string]string) { m["API_URL"] = "https://api.apparule.com" },
		"production in the db url":  db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/apparule?sslmode=require&application_name=apparule-website"),
		"production database host":  db("postgres://cuesoft:x@apparule-db-apparule-website.a.aivencloud.com:12345/apparule?sslmode=require"),
		"other aiven project":       db("postgres://cuesoft:x@sandbox-db-other.a.aivencloud.com:12345/apparule?sslmode=require"),
		"look-alike host":           db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com.evil.example:1/apparule?sslmode=require"),
		"prefixed look-alike host":  db("postgres://cuesoft:x@evil-sandbox-db-sandbox-e306a.a.aivencloud.com:1/apparule?sslmode=require"),
		"local database":            db("postgres://apparule_app:apparule_app@localhost:5432/apparule?sslmode=require"),
		"private address":           db("postgres://cuesoft:x@10.1.2.3:5432/apparule?sslmode=require"),
		"host override":             db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/apparule?sslmode=require&host=10.1.2.3"),
		"hostaddr override":         db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/apparule?sslmode=require&hostaddr=10.1.2.3"),
		"another product database":  db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/ayoni?sslmode=require"),
		"the shared cuesoft db":     db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/cuesoft?sslmode=require"),
		"admin role":                db("postgres://avnadmin:x@sandbox-db-sandbox-e306a.a.aivencloud.com/apparule?sslmode=require"),
		"no tls":                    db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/apparule?sslmode=disable"),
		"tls unset":                 db("postgres://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/apparule"),
		"not postgres":              db("mysql://cuesoft:x@sandbox-db-sandbox-e306a.a.aivencloud.com/apparule?sslmode=require"),
		"missing database":          func(m map[string]string) { delete(m, "DATABASE_URL") },
		"s3 driver":                 func(m map[string]string) { m["STORAGE_DRIVER"] = "s3" },
		"other bucket":              func(m map[string]string) { m["STORAGE_BUCKET"] = "some-other-bucket" },
		"local bucket":              func(m map[string]string) { m["STORAGE_BUCKET"] = "apparule-local" },
		"other prefix":              func(m map[string]string) { m["STORAGE_PREFIX"] = "expendit/stg" },
		"no prefix":                 func(m map[string]string) { delete(m, "STORAGE_PREFIX") },
		"inside cloud run":          func(m map[string]string) { m["K_SERVICE"] = "apparule-api-common" },
		"inside kubernetes":         func(m map[string]string) { m["KUBERNETES_SERVICE_HOST"] = "10.0.0.1" },
		"inside ci":                 func(m map[string]string) { m["CI"] = "true" },
		"inside github actions":     func(m map[string]string) { m["GITHUB_ACTIONS"] = "true" },
		"detect accounts":           func(m map[string]string) { m["SEED_DETECT_ACCOUNTS"] = "1" },
		"unknown action":            func(m map[string]string) { m["SEED_ACTION"] = "wipe" },
		"unknown mode":              func(m map[string]string) { m["SEED_MODE"] = "yes" },
		"write without confirm":     func(m map[string]string) { m["SEED_MODE"] = "write" },
		"missing photographs":       func(m map[string]string) { delete(m, "SEED_IMAGES_DIR") },
		"unknown target":            func(m map[string]string) { m["SEED_TARGET"] = "staging" },
		"production target":         func(m map[string]string) { m["SEED_TARGET"] = "production" },
		"confirm without mode":      func(m map[string]string) { m["SEED_MODE"] = "write"; m["SEED_CONFIRM"] = "sandbox" },
		"local confirmation reused": func(m map[string]string) { m["SEED_MODE"] = "write"; m["SEED_CONFIRM"] = "local" },
	}
	for name, mutate := range cases {
		t.Run(name, func(t *testing.T) {
			env := sandboxEnv()
			mutate(env)
			_, err := fromEnv(env)
			if err == nil {
				t.Fatal("the sandbox seed accepted a target that is not the sandbox")
			}
			t.Log(err)
		})
	}
	if len(cases) < 40 {
		t.Fatal("the refusal table shrank")
	}
}

func TestSandboxTargetNeverRelaxesTheLocalGuard(t *testing.T) {
	// The sandbox's values do not pass as the local stack, and local values do not pass as the sandbox.
	env := sandboxEnv()
	env["SEED_TARGET"] = "local"
	if _, err := fromEnv(env); err == nil {
		t.Fatal("sandbox values passed the local guard")
	}
	env = localEnv()
	env["SEED_TARGET"] = "sandbox"
	env["SEED_GCP_PROJECT"] = SandboxProject
	if _, err := fromEnv(env); err == nil {
		t.Fatal("local values passed the sandbox guard")
	}
}

// ── The load on a database ──────────────────────────────────────────────

func sandboxOptions(dir string) Options {
	return Options{ImagesDir: dir, Sandbox: true, Now: time.Now}
}

func sandboxServices(db *repository.DB, store storage.Store) *service.Services {
	return &service.Services{DB: db, Store: store, Now: time.Now,
		Config: &config.Config{Auth: config.Auth{JWTSecret: "test-secret-test-secret-test-secret!", JWTAccessTTL: time.Hour}}}
}

// realAccount is someone who signed in with Google: not the seed.
func realAccount(t *testing.T, db *repository.DB, username string) string {
	t.Helper()
	ctx := context.Background()
	var id string
	err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		id, err = repository.CreateAccount(ctx, tx, repository.NewAccount{GoogleSub: "g-" + username, Email: username + "@person.example.com", Username: username, DisplayName: "Real " + username})
		if err != nil {
			return err
		}
		_, err = tx.Exec(ctx, `UPDATE account SET age_band = '18_plus', age_checked_at = now() WHERE id = $1`, id)
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	return id
}

// ownedRows counts every row a person owns that the seed could touch.
func ownedRows(t *testing.T, db *repository.DB, id string) []int {
	t.Helper()
	var out []int
	for _, q := range []string{
		`SELECT count(*) FROM follow WHERE follower_id = $1`,
		`SELECT count(*) FROM post_like WHERE account_id = $1`,
		`SELECT count(*) FROM post_save WHERE account_id = $1`,
		`SELECT count(*) FROM repost WHERE account_id = $1`,
		`SELECT count(*) FROM comment WHERE author_id = $1`,
		`SELECT count(*) FROM request WHERE customer_account_id = $1 OR designer_account_id = $1`,
		`SELECT count(*) FROM notification WHERE account_id = $1`,
		`SELECT count(*) FROM conversation_member WHERE account_id = $1`,
		`SELECT count(*) FROM event_rsvp WHERE account_id = $1`,
		`SELECT count(*) FROM measurement_session s JOIN workspace_member m ON m.workspace_id = s.workspace_id WHERE m.account_id = $1`,
		`SELECT count(*) FROM story_view WHERE viewer_id = $1`,
		`SELECT count(*) FROM block WHERE blocker_id = $1 OR blocked_id = $1`,
	} {
		out = append(out, count(t, db, q, id))
	}
	return out
}

// accountRow is the whole account row as text, so any change to it shows.
func accountRow(t *testing.T, db *repository.DB, id string) string {
	t.Helper()
	var row string
	err := db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		return tx.QueryRow(context.Background(), `SELECT a::text FROM account a WHERE id = $1`, id).Scan(&row)
	})
	if err != nil {
		t.Fatal(err)
	}
	return row
}

func TestSandboxLoadIsInertAndKeepsRealPeopleUntouched(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	// Two real people before the load: a shopper and a designer with a post of her own.
	shopper := realAccount(t, db, "real.shopper")
	designer := realAccount(t, db, "real.designer")
	var ownPost string
	err = db.AsSystem(ctx, func(tx pgx.Tx) error {
		d, err := repository.EnableDesigner(ctx, tx, designer, "Real Designer", "I sew")
		if err != nil {
			return err
		}
		ownPost, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: d, Caption: "My own look", StyleTags: []string{"real"}, TurnaroundDays: 7},
			[]repository.NewPostMedia{{Key: "apparule/test/media/real/0.jpg", AltText: "real", Width: 10, Height: 10}})
		return err
	})
	if err != nil {
		t.Fatal(err)
	}
	beforeShopper, beforeDesigner := accountRow(t, db, shopper), accountRow(t, db, designer)
	beforeShopperRows, beforeDesignerRows := ownedRows(t, db, shopper), ownedRows(t, db, designer)
	postRow := func() string {
		var row string
		_ = db.AsSystem(ctx, func(tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT p::text FROM post p WHERE id = $1`, ownPost).Scan(&row)
		})
		return row
	}
	beforePost := postRow()

	o := sandboxOptions(writeImages(t, spec))
	first, err := Run(ctx, db, store, o)
	if err != nil {
		t.Fatal(err)
	}

	// (a) Nobody can sign in as a seed account, and each is marked, listed and on the reserved domain.
	if n := count(t, db, `SELECT count(*) FROM account WHERE seed_set = $1`, SeedSet); n != len(spec.Accounts)+1 {
		t.Fatalf("%d marked accounts, want %d", n, len(spec.Accounts)+1)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE lower(email) LIKE '%@' || $1 AND seed_set IS NULL`, EmailDomain); n != 0 {
		t.Fatalf("%d accounts on %s are not marked", n, EmailDomain)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL AND (google_sub IS NOT NULL OR apple_sub IS NOT NULL OR lower(email) NOT LIKE '%@apparule.test')`); n != 0 {
		t.Fatalf("%d seed accounts have a sign-in link or a deliverable address", n)
	}
	if n := count(t, db, `SELECT count(*) FROM device_token t JOIN account a ON a.id = t.account_id WHERE a.seed_set IS NOT NULL`); n != 0 {
		t.Fatalf("%d push tokens on seed accounts", n)
	}
	svc := sandboxServices(db, store)
	for _, username := range []string{"maisonadaora", walker.Username, spec.Accounts[len(spec.Accounts)-1].Username} {
		id := principalOf(t, db, username).AccountID
		if _, err := svc.IssueSession(ctx, id); !errors.Is(err, auth.ErrAccountDisabled) {
			t.Fatalf("a session was issued for seed account %s: %v", username, err)
		}
		err := db.AsSystem(ctx, func(tx pgx.Tx) error { return repository.BindGoogleSub(ctx, tx, id, "stolen") })
		if err == nil {
			t.Fatalf("a Google subject was bound to seed account %s", username)
		}
		err = db.AsSystem(ctx, func(tx pgx.Tx) error { return repository.BindAppleSub(ctx, tx, id, "stolen") })
		if err == nil {
			t.Fatalf("an Apple subject was bound to seed account %s", username)
		}
	}
	if _, err := svc.IssueSession(ctx, shopper); err != nil {
		t.Fatalf("a real account could no longer sign in: %v", err)
	}

	// (b) Inert: nothing was queued to send, no ledger or money object exists, no job can act on a seed order.
	for _, q := range []string{
		`SELECT count(*) FROM outbox`, `SELECT count(*) FROM ledger_entry`, `SELECT count(*) FROM payment_outcome`,
		`SELECT count(*) FROM ad_campaign`, `SELECT count(*) FROM ad_charge`, `SELECT count(*) FROM live_stream`,
		`SELECT count(*) FROM payment WHERE state = 'pending'`, `SELECT count(*) FROM payment_attempt WHERE reference LIKE 'apr\_%'`,
		`SELECT count(*) FROM payment WHERE reference LIKE 'apr\_%'`, `SELECT count(*) FROM email_login_code`,
	} {
		if n := count(t, db, q); n != 0 {
			t.Fatalf("%s = %d after a sandbox load", q, n)
		}
	}
	if count(t, db, `SELECT count(*) FROM request`) == 0 || count(t, db, `SELECT count(*) FROM payment`) == 0 {
		t.Fatal("the load wrote no orders, so the checks above prove nothing")
	}
	due := func() int {
		n := 0
		err := db.AsSystem(ctx, func(tx pgx.Tx) error {
			for _, c := range [][2]string{{"quoted", "quoted_at"}, {"paid", "paid"}, {"shipped", "shipped_at"}} {
				ids, err := repository.DueOrders(ctx, tx, c[0], c[1], 0)
				if err != nil {
					return err
				}
				n += len(ids)
			}
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
		return n
	}
	if n := due(); n != 0 {
		t.Fatalf("the orders sweep finds %d seed orders to act on", n)
	}
	// Falsify the guard: without the mark the same orders are due.
	rollback := errors.New("rollback")
	err = db.AsSystem(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE account SET seed_set = NULL`); err != nil {
			return err
		}
		n := 0
		for _, c := range [][2]string{{"quoted", "quoted_at"}, {"paid", "paid"}, {"shipped", "shipped_at"}} {
			ids, err := repository.DueOrders(ctx, tx, c[0], c[1], 0)
			if err != nil {
				return err
			}
			n += len(ids)
		}
		if n == 0 {
			t.Error("the due-orders guard is not tested: no seed order is due without the mark")
		}
		return rollback
	})
	if !errors.Is(err, rollback) {
		t.Fatal(err)
	}

	// (c) Idempotent.
	snapshot := func() []int {
		var out []int
		for _, q := range []string{"account", "designer_profile", "post", "post_media", "post_like", "post_save", "comment", "follow", "request",
			"order_event", "thread_message", "payment", "notification", "measurement_session", "payout", "workspace", "story_item", "event", "fashion_week", "repost", "conversation"} {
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
		t.Fatalf("a second run changed the row counts: %v then %v", before, after)
	}
	if second.Created != (Counts{}) || first.Totals != second.Totals {
		t.Fatalf("a second run created rows or changed the totals: %+v", second.Created)
	}

	// (d) Real people's data is exactly as it was.
	if len(first.Walkers) != 0 || len(second.Walkers) != 0 {
		t.Fatalf("a sandbox load made walkers: %v", first.Walkers)
	}
	if got := accountRow(t, db, shopper); got != beforeShopper {
		t.Fatalf("the real shopper's account row changed:\n%s\n%s", beforeShopper, got)
	}
	if got := accountRow(t, db, designer); got != beforeDesigner {
		t.Fatalf("the real designer's account row changed")
	}
	if fmt.Sprint(ownedRows(t, db, shopper)) != fmt.Sprint(beforeShopperRows) || fmt.Sprint(ownedRows(t, db, designer)) != fmt.Sprint(beforeDesignerRows) {
		t.Fatalf("the seed gave a real account follows, likes, saves, orders, notifications, chats or RSVPs: %v %v", ownedRows(t, db, shopper), ownedRows(t, db, designer))
	}
	if postRow() != beforePost {
		t.Fatal("the real designer's post changed")
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NULL`); n != 2 {
		t.Fatalf("%d real accounts, want 2", n)
	}

	// (e) Media: every object is under media/, avatars are keys of objects that exist, nothing from Reels or live.
	for k := range store.objects {
		if !strings.HasPrefix(k, "apparule/test/media/") {
			t.Fatalf("object %s is outside media/", k)
		}
		if strings.Contains(k, "/video/") || strings.Contains(k, "seed-live-") {
			t.Fatalf("object %s belongs to Reels or live streams", k)
		}
	}
	var avatar string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT avatar_url FROM account WHERE username = 'maisonadaora'`).Scan(&avatar)
	}); err != nil {
		t.Fatal(err)
	}
	if avatar != "apparule/test/media/seed/avatars/maisonadaora.jpg" {
		t.Fatalf("avatar %q, want the object key", avatar)
	}
	if _, ok := store.objects["apparule/test/media/seed/avatars/maisonadaora.jpg"]; !ok {
		t.Fatal("the avatar object is not in the store")
	}
	var posts int
	_ = db.AsSystem(ctx, func(tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM post_media m JOIN post p ON p.id = m.post_id JOIN designer_profile d ON d.id = p.designer_id
			JOIN account a ON a.id = d.account_id WHERE a.seed_set IS NOT NULL`).Scan(&posts)
	})
	for _, k := range []string{"apparule/test/media/" + seedID("post", "adaora-ivory-mermaid") + "/0.jpg"} {
		if _, ok := store.objects[k]; !ok {
			t.Fatalf("post object %s is not in the store", k)
		}
	}
	if posts != first.Totals.PostImages {
		t.Fatalf("%d post images in rows, %d in the totals", posts, first.Totals.PostImages)
	}

	// Accounts an earlier run left bare, and their activity rows, get their avatars on a rerun without a second row of anything.
	notes := count(t, db, `SELECT count(*) FROM notification`)
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		if _, err := tx.Exec(ctx, `UPDATE account SET avatar_url = NULL WHERE seed_set IS NOT NULL`); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE notification SET actor = actor - 'avatar_url' WHERE actor IS NOT NULL`)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if _, err := Run(ctx, db, store, sandboxOptions(writeImages(t, spec))); err != nil {
		t.Fatal(err)
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL AND avatar_url IS NULL`); n != 0 {
		t.Fatalf("%d seed accounts are still bare after a rerun", n)
	}
	if n := count(t, db, `SELECT count(*) FROM notification WHERE actor IS NOT NULL AND actor->>'avatar_url' IS NULL`); n != 0 {
		t.Fatalf("%d activity rows kept an actor without an avatar", n)
	}
	if n := count(t, db, `SELECT count(*) FROM notification`); n != notes {
		t.Fatalf("a rerun changed the activity rows from %d to %d", notes, n)
	}
}

func TestSandboxRefusesDetection(t *testing.T) {
	db := testDB(t)
	spec, _ := Load()
	o := sandboxOptions(writeImages(t, spec))
	o.DetectAccounts = true
	if _, err := Run(context.Background(), db, newStore(), o); err == nil {
		t.Fatal("a detecting sandbox load ran")
	}
	if n := count(t, db, `SELECT count(*) FROM account`); n != 0 {
		t.Fatalf("%d accounts after a refused run", n)
	}
}

// The sandbox gets Reels so its feeds are not empty, but only from the
// owner-generated clips: stock footage has no releases and stays local.
func TestSandboxLoadsOnlyGeneratedReels(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, _ := Load()
	keys, want := []string{}, map[string]bool{}
	for _, v := range spec.Reels {
		keys = append(keys, v.Key)
		if sandboxClip(v.Key) {
			want[reelPostID(v.Key)] = true
		}
	}
	if len(want) == 0 || len(want) == len(keys) {
		t.Fatalf("%d of %d seed Reels are generated: the test proves nothing", len(want), len(keys))
	}
	o := sandboxOptions(writeImages(t, spec))
	o.ReelsDir = reelsDir(t, keys...)
	if _, err := Run(ctx, db, store, o); err != nil {
		t.Fatal(err)
	}
	var got []string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) (err error) {
		got, err = textColumn(&run{ctx: ctx}, tx, `SELECT id::text FROM post WHERE kind IN ('reel', 'replay') AND playback_state = 'ready'`)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if len(got) != len(want) {
		t.Fatalf("%d ready Reels on the sandbox, want the %d generated ones", len(got), len(want))
	}
	for _, id := range got {
		if !want[id] {
			t.Fatalf("Reel %s is stock footage on the sandbox", id)
		}
	}
	for k := range store.objects {
		if strings.Contains(k, "/video/") && !want[strings.Split(strings.SplitN(k, "/video/", 2)[1], "/")[0]] {
			t.Fatalf("object %s is stock footage on the sandbox", k)
		}
		if strings.HasSuffix(k, ".mp4") {
			t.Fatalf("object %s is a video story or source on the sandbox", k)
		}
	}
	if n := count(t, db, `SELECT count(*) FROM outbox`); n != 0 {
		t.Fatalf("%d outbox rows: a seeded Reel queued work", n)
	}
	if _, err := Remove(ctx, db, store, RemoveOptions{}); err != nil {
		t.Fatal(err)
	}
	for k := range store.objects {
		if strings.Contains(k, "/video/") {
			t.Fatalf("object %s outlived the removal", k)
		}
	}
}

// ── Real accounts beside the seed ───────────────────────────────────────

func TestRealAccountsCoexistWithTheSeed(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, _ := Load()
	me := realAccount(t, db, "real.shopper")
	other := realAccount(t, db, "real.designer")
	var ownPost string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		d, err := repository.EnableDesigner(ctx, tx, other, "Real Designer", "I sew")
		if err != nil {
			return err
		}
		ownPost, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: d, Caption: "My own look", StyleTags: []string{"real"}, TurnaroundDays: 7},
			[]repository.NewPostMedia{{Key: "apparule/test/media/real/0.jpg", AltText: "real", Width: 10, Height: 10}})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if _, err := Run(ctx, db, store, sandboxOptions(writeImages(t, spec))); err != nil {
		t.Fatal(err)
	}
	svc := sandboxServices(db, store)
	viewer := principalOf(t, db, "real.shopper")

	// The data reads back through the shapes the apps read, for a real viewer and for a seed shopper.
	for _, who := range []string{"real.shopper", ""} {
		rb, err := CheckReadBack(ctx, db, store, who)
		if err != nil {
			t.Fatal(err)
		}
		if len(rb.Problems) > 0 {
			t.Fatalf("viewer %q: %v", who, rb.Problems)
		}
		if rb.Profile != 1 || rb.PostsOnProfile == 0 || rb.Media != 1 || rb.CommentsOnPost == 0 || rb.OrderEvents == 0 || rb.Feed == 0 || rb.Suggested == 0 {
			t.Fatalf("viewer %q read back %+v", who, rb)
		}
	}

	// A new person starts with a full For You feed and designers to follow, with their own designer's post among them.
	fy, err := svc.Feed(ctx, viewer, "for_you", "", 200)
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]bool{}
	for _, it := range fy.Items {
		seen[it.ID] = true
	}
	if len(fy.Items) < 20 || !seen[ownPost] || !seen[seedID("post", "adaora-ivory-mermaid")] {
		t.Fatalf("For You holds %d items, the real post %v, a seed post %v", len(fy.Items), seen[ownPost], seen[seedID("post", "adaora-ivory-mermaid")])
	}
	if fl, err := svc.Feed(ctx, viewer, "following", "", 50); err != nil || len(fl.Items) != 0 {
		t.Fatalf("Following should start empty for a new person: %v %d", err, len(fl.Items))
	}
	sug, err := svc.SuggestedDesigners(ctx, viewer, service.Paging{Limit: 40})
	if err != nil {
		t.Fatal(err)
	}
	if ids, _ := pageIDs(sug); len(ids) < 10 {
		t.Fatalf("%d designers suggested beside %d seed designers", len(ids), 15)
	}
	found, err := svc.SearchDesigners(ctx, viewer, "adaora", service.Paging{Limit: 10})
	if err != nil {
		t.Fatal(err)
	}
	if ids, _ := pageIDs(found); len(ids) == 0 {
		t.Fatal("search finds no seed designer")
	}

	// Follow, like, save and comment on seed content, and follow a real designer, all as a real person.
	if err := svc.SetFollow(ctx, viewer, "maisonadaora", true); err != nil {
		t.Fatal(err)
	}
	if err := svc.SetFollow(ctx, viewer, "real.designer", true); err != nil {
		t.Fatal(err)
	}
	post := seedID("post", "adaora-ivory-mermaid")
	if err := svc.SetLike(ctx, viewer, post, true); err != nil {
		t.Fatal(err)
	}
	if err := svc.SetSave(ctx, viewer, post, true); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.AddComment(ctx, viewer, post, "Beautiful work", nil); err != nil {
		t.Fatal(err)
	}
	fl, err := svc.Feed(ctx, viewer, "following", "", 100)
	if err != nil {
		t.Fatal(err)
	}
	var fromSeed, fromReal int
	for _, it := range fl.Items {
		switch {
		case it.ID == ownPost:
			fromReal++
		case it.Designer.Username == "maisonadaora":
			fromSeed++
		}
	}
	if fromSeed == 0 || fromReal != 1 {
		t.Fatalf("Following shows %d looks from the followed seed designer and %d from the real one", fromSeed, fromReal)
	}
	prof, err := svc.Profile(ctx, viewer, "maisonadaora")
	if err != nil || prof.ViewerFollows == nil || !*prof.ViewerFollows || prof.Designer.FollowersCount < 2 {
		t.Fatalf("profile after following: %v %+v", err, prof)
	}
	pg, err := svc.Post(ctx, viewer, post)
	if err != nil || !pg.Liked || !pg.Saved || pg.LikeCount < 1 {
		t.Fatalf("post after liking: %v %+v", err, pg)
	}

	// The seed run again leaves the real person's follows, likes, save and comment as they are.
	rows := ownedRows(t, db, me)
	if _, err := Run(ctx, db, store, sandboxOptions(writeImages(t, spec))); err != nil {
		t.Fatal(err)
	}
	if got := ownedRows(t, db, me); fmt.Sprint(got) != fmt.Sprint(rows) {
		t.Fatalf("a rerun changed a real person's rows: %v then %v", rows, got)
	}
	// Seed and real accounts together do not break the follower counts the profile shows.
	if n := count(t, db, `SELECT count(*) FROM designer_profile d WHERE (SELECT count(*) FROM follow f WHERE f.designer_id = d.id) < 0`); n != 0 {
		t.Fatal("negative follower counts")
	}
}

// ── Removal ─────────────────────────────────────────────────────────────

type noDelete struct{ *memStore }

func (noDelete) Delete(context.Context, string) error {
	return errors.New("a dry run deleted an object")
}

func TestSandboxRemoveTakesExactlyTheSeed(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, _ := Load()
	me := realAccount(t, db, "real.shopper")
	other := realAccount(t, db, "real.designer")
	var ownPost string
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		d, err := repository.EnableDesigner(ctx, tx, other, "Real Designer", "I sew")
		if err != nil {
			return err
		}
		ownPost, err = repository.InsertPost(ctx, tx, repository.NewPost{DesignerID: d, Caption: "My own look", StyleTags: []string{"real"}, TurnaroundDays: 7},
			[]repository.NewPostMedia{{Key: "apparule/test/media/real/0.jpg", AltText: "real", Width: 10, Height: 10}})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	store.objects["apparule/test/media/real/0.jpg"] = []byte("real")
	store.objects["apparule/test/captures/someone/1.jpg"] = []byte("capture")
	if _, err := Run(ctx, db, store, sandboxOptions(writeImages(t, spec))); err != nil {
		t.Fatal(err)
	}
	svc := sandboxServices(db, store)
	viewer := principalOf(t, db, "real.shopper")
	if err := svc.SetFollow(ctx, viewer, "maisonadaora", true); err != nil {
		t.Fatal(err)
	}
	if err := svc.SetLike(ctx, viewer, seedID("post", "adaora-ivory-mermaid"), true); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.AddComment(ctx, viewer, seedID("post", "adaora-ivory-mermaid"), "Beautiful work", nil); err != nil {
		t.Fatal(err)
	}
	objectsBefore := len(store.objects)

	// A dry run counts, and deletes nothing.
	dry, err := Remove(ctx, db, noDelete{store}, RemoveOptions{DryRun: true})
	if err == nil {
		t.Fatalf("a real comment on the seed did not stop the removal: %+v", dry)
	}
	if !strings.Contains(err.Error(), "comments") || len(store.objects) != objectsBefore || count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL`) == 0 {
		t.Fatalf("the refusal changed something or named the wrong thing: %v", err)
	}

	// The person's comment on a seed post is theirs: remove it, then the seed goes.
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `DELETE FROM comment WHERE author_id = $1`, me)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	dry, err = Remove(ctx, db, noDelete{store}, RemoveOptions{DryRun: true})
	if err != nil {
		t.Fatal(err)
	}
	if dry.Accounts != len(spec.Accounts)+1 || dry.Posts == 0 || dry.Orders == 0 || dry.RealFollows != 1 || dry.RealLikes != 1 || len(store.objects) != objectsBefore {
		t.Fatalf("dry run: %+v, %d objects", dry, len(store.objects))
	}
	if count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL`) != len(spec.Accounts)+1 {
		t.Fatal("a dry run deleted accounts")
	}

	mineBefore := accountRow(t, db, me)
	res, err := Remove(ctx, db, store, RemoveOptions{})
	if err != nil {
		t.Fatal(err)
	}
	if res.Accounts != len(spec.Accounts)+1 || res.Objects == 0 || res.Designers != 15 {
		t.Fatalf("removed %+v", res)
	}
	empty := []string{
		`SELECT count(*) FROM account WHERE seed_set IS NOT NULL`, `SELECT count(*) FROM account WHERE lower(email) LIKE '%@apparule.test'`,
		`SELECT count(*) FROM request`, `SELECT count(*) FROM payment`, `SELECT count(*) FROM payout`, `SELECT count(*) FROM thread_message`,
		`SELECT count(*) FROM event`, `SELECT count(*) FROM fashion_week`, `SELECT count(*) FROM story_item`, `SELECT count(*) FROM conversation`,
		`SELECT count(*) FROM media`, `SELECT count(*) FROM notification`, `SELECT count(*) FROM follow`, `SELECT count(*) FROM post_like`,
	}
	for _, q := range empty {
		if n := count(t, db, q); n != 0 {
			t.Fatalf("%s = %d after the removal", q, n)
		}
	}
	if n := count(t, db, `SELECT count(*) FROM designer_profile WHERE account_id <> $1`, other); n != 0 {
		t.Fatalf("%d seed designer profiles left", n)
	}
	if n := count(t, db, `SELECT count(*) FROM workspace WHERE id NOT IN (SELECT workspace_id FROM workspace_member WHERE account_id = ANY($1))`, []string{me, other}); n != 0 {
		t.Fatalf("%d seed workspaces left", n)
	}
	if n := count(t, db, `SELECT count(*) FROM post WHERE id <> $1`, ownPost); n != 0 {
		t.Fatalf("%d seed posts left", n)
	}
	// Real people, their post and their objects are all still there.
	if got := accountRow(t, db, me); got != mineBefore {
		t.Fatal("the real shopper's account changed")
	}
	if count(t, db, `SELECT count(*) FROM account`) != 2 || count(t, db, `SELECT count(*) FROM post WHERE id = $1`, ownPost) != 1 {
		t.Fatal("a real account or post was removed")
	}
	if fmt.Sprint(ownedRows(t, db, me)) != fmt.Sprint(make([]int, 12)) {
		t.Fatalf("the real shopper's rows after the removal: %v", ownedRows(t, db, me))
	}
	for _, k := range []string{"apparule/test/media/real/0.jpg", "apparule/test/captures/someone/1.jpg"} {
		if _, ok := store.objects[k]; !ok {
			t.Fatalf("the removal deleted %s, which the seed did not write", k)
		}
	}
	if len(store.objects) != 2 {
		var left []string
		for k := range store.objects {
			left = append(left, k)
		}
		t.Fatalf("%d seed objects are left: %v", len(store.objects)-2, left)
	}
	// Idempotent: nothing left to remove, nothing changes.
	again, err := Remove(ctx, db, store, RemoveOptions{})
	if err != nil || again.Accounts != 0 || again.Posts != 0 || again.Orders != 0 || again.Objects != 0 && len(store.objects) != 2 {
		t.Fatalf("a second removal: %v %+v", err, again)
	}
	// And the seed loads again after a removal.
	if _, err := Run(ctx, db, store, sandboxOptions(writeImages(t, spec))); err != nil {
		t.Fatal(err)
	}
	if count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL`) != len(spec.Accounts)+1 {
		t.Fatal("the seed did not load again")
	}
}

func TestSandboxRemoveRefusesAnOrderOfARealAccount(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	store := newStore()
	spec, _ := Load()
	me := realAccount(t, db, "real.shopper")
	if _, err := Run(ctx, db, store, sandboxOptions(writeImages(t, spec))); err != nil {
		t.Fatal(err)
	}
	// The real shopper requests a look of a seed designer.
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		var post, caption, designer, designerAccount string
		if err := tx.QueryRow(ctx, `SELECT p.id::text, p.caption, d.id::text, d.account_id::text FROM post p JOIN designer_profile d ON d.id = p.designer_id LIMIT 1`).
			Scan(&post, &caption, &designer, &designerAccount); err != nil {
			return err
		}
		_, err := repository.InsertOrder(ctx, tx, repository.NewOrder{PostID: post, PostCaption: caption, PostThumbKey: "k", CustomerAccountID: me, DesignerID: designer,
			DesignerAccountID: designerAccount, Delivery: model.Delivery{RecipientName: "R", Phone: "1", Line1: "1 Road", City: "X", State: "Y", Country: "NG"},
			Snapshot: model.SnapshotValues{Method: "manual", MeasuredAt: time.Now()}, Currency: "NGN"})
		return err
	}); err != nil {
		t.Fatal(err)
	}
	if _, err := Remove(ctx, db, store, RemoveOptions{}); err == nil || !strings.Contains(err.Error(), "orders") {
		t.Fatalf("an order of a real account did not stop the removal: %v", err)
	}
	if count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL`) == 0 {
		t.Fatal("the refused removal deleted accounts")
	}
}

// ── The plan ────────────────────────────────────────────────────────────

func TestSandboxPlanWritesNothingAndFindsTheBlockers(t *testing.T) {
	db := testDB(t)
	ctx := context.Background()
	spec, _ := Load()
	dir := writeImages(t, spec)
	realAccount(t, db, "real.shopper")
	snap := func() []int {
		return []int{count(t, db, `SELECT count(*) FROM account`), count(t, db, `SELECT count(*) FROM post`), count(t, db, `SELECT count(*) FROM fashion_week`),
			count(t, db, `SELECT count(*) FROM schema_migration`)}
	}
	before := snap()
	plan, err := PlanLoad(ctx, db, dir)
	if err != nil {
		t.Fatal(err)
	}
	if fmt.Sprint(snap()) != fmt.Sprint(before) {
		t.Fatal("the plan wrote to the database")
	}
	if plan.Accounts != len(spec.Accounts)+1 || plan.Designers != 15 || plan.Posts < 100 || plan.Orders == 0 || plan.Objects == 0 || plan.Bytes == 0 ||
		plan.RealAccountsNow != 1 || plan.SeedAccountsNow != 0 || len(plan.Blockers) != 0 {
		t.Fatalf("plan %+v", plan)
	}

	// A real account on a seed username blocks the load; the load itself fails closed too.
	realAccount(t, db, "maisonadaora")
	blockers, _, _, err := Preflight(ctx, db, spec)
	if err != nil || len(blockers) != 1 || !strings.Contains(blockers[0], "maisonadaora") {
		t.Fatalf("blockers %v %v", blockers, err)
	}
	if _, err := Run(ctx, db, newStore(), sandboxOptions(dir)); err == nil {
		t.Fatal("the load ran over a real account's username")
	}
	if n := count(t, db, `SELECT count(*) FROM account WHERE seed_set IS NOT NULL`); n != 0 {
		t.Fatalf("a failed load left %d accounts", n)
	}

	// A foreign fashion week with a seed slug blocks the load and is never overwritten.
	slugs, _ := fashionWeekSlugs()
	real := principalOf(t, db, "real.shopper").AccountID
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO fashion_week (slug, name, city, country, starts_on, ends_on, source_url, created_by)
			VALUES ($1, 'Staff week', 'X', 'Y', '2026-01-01', '2026-01-02', 'https://x.example', $2)`, slugs[0], real)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	blockers, _, _, _ = Preflight(ctx, db, spec)
	if len(blockers) != 2 || !strings.Contains(strings.Join(blockers, " "), slugs[0]) {
		t.Fatalf("blockers %v", blockers)
	}

	// Migrations behind block the load.
	if err := db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `DELETE FROM schema_migration WHERE version = $1`, migrations.Names()[len(migrations.Names())-1])
		return err
	}); err != nil {
		t.Fatal(err)
	}
	blockers, _, _, _ = Preflight(ctx, db, spec)
	if len(blockers) != 1 || !strings.Contains(blockers[0], "migrations are not applied") {
		t.Fatalf("blockers %v", blockers)
	}
}

func TestNamesProductionMatchesHostsExactly(t *testing.T) {
	for _, v := range []string{"https://apparule.com", "https://www.apparule.com/x", "https://api.apparule.com", "https://media.apparule.com", "https://video.apparule.com", "https://a.com,https://apparule.com", "apparule-website", "https://apparule-website--apparule-website.us-central1.hosted.app", "apparule-website.firebasestorage.app"} {
		if _, bad := namesProduction(v); !bad {
			t.Errorf("%q passed the production guard", v)
		}
	}
	for _, v := range []string{"https://staging.apparule.com", "https://staging-api.apparule.com", "https://staging-media.apparule.com", "https://apparule.cuesoft.io", "https://apparule-website--sandbox-e306a.us-east4.hosted.app", ""} {
		if m, bad := namesProduction(v); bad {
			t.Errorf("%q refused as production (%s)", v, m)
		}
	}
}
