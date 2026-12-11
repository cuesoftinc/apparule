package service_test

import (
	"bytes"
	"context"
	"crypto/ed25519"
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha512"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	embeddedpostgres "github.com/fergusstrange/embedded-postgres"
	"github.com/golang-jwt/jwt/v5"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/middleware"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
	"github.com/cuesoftinc/apparule/api/common/internal/ticket"
	"github.com/cuesoftinc/apparule/api/common/migrations"
)

// The integration suite runs against a real Postgres as a NON-superuser
// role that owns the tables, so FORCE row-level security is enforced. It
// uses TEST_DATABASE_URL (a superuser URL) when set, else an embedded
// Postgres.

type memStore struct {
	objects map[string][]byte
	// probe runs at the start of every object call; setup points it at the
	// pool so any call made while a transaction holds a connection fails.
	probe func(op string)
}

func (m *memStore) Bucket() string { return "test" }
func (m *memStore) Prefix() string { return "apparule/test" }
func (m *memStore) Put(_ context.Context, k string, d []byte, _ string) error {
	m.probe("put")
	m.objects[k] = d
	return nil
}
func (m *memStore) Get(_ context.Context, k string) ([]byte, error) {
	m.probe("get")
	d, ok := m.objects[k]
	if !ok {
		return nil, storage.ErrMissing
	}
	return d, nil
}
func (m *memStore) Delete(_ context.Context, k string) error {
	m.probe("delete")
	delete(m.objects, k)
	return nil
}
func (m *memStore) List(_ context.Context, prefix string) ([]storage.Object, error) {
	m.probe("list")
	var out []storage.Object // Created is the zero time: every object reads as old
	for k := range m.objects {
		if strings.HasPrefix(k, prefix) {
			out = append(out, storage.Object{Key: k})
		}
	}
	return out, nil
}
func (m *memStore) Copy(_ context.Context, src, dst string) error {
	m.probe("copy")
	d, ok := m.objects[src]
	if !ok {
		return storage.ErrMissing
	}
	m.objects[dst] = d
	return nil
}
func (m *memStore) SignedURL(_ context.Context, k string, _ time.Duration) (string, error) {
	m.probe("signed url")
	return "https://signed.test/" + k, nil
}

const paystackSecret = "sk_test_secret"

type env struct {
	db       *repository.DB
	store    *memStore
	contract *kafka.Contract
	s        *service.Services
}

// The package shares one Postgres (embedded unless TEST_DATABASE_URL is set)
// and migrates once into a template; each test copies the template.
var (
	templateOnce sync.Once
	templateErr  error
	superURL     string
	templateName string
	embedded     *embeddedpostgres.EmbeddedPostgres
	embeddedDir  string
)

func TestMain(m *testing.M) {
	exit := m.Run()
	if embedded == nil && templateName != "" {
		_ = superExec(context.Background(), `DROP DATABASE IF EXISTS `+templateName+` WITH (FORCE)`)
	}
	if embedded != nil {
		_ = embedded.Stop()
	}
	if embeddedDir != "" {
		_ = os.RemoveAll(embeddedDir)
	}
	os.Exit(exit)
}

func freePort() (uint32, error) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return 0, err
	}
	defer l.Close()
	return uint32(l.Addr().(*net.TCPAddr).Port), nil
}

// appURL is the non-superuser URL for a database on the shared server.
func appURL(dbName string) string {
	u := strings.Replace(superURL, "postgres:postgres@", "apparule_app:app@", 1)
	return u[:strings.LastIndex(u, "/")+1] + dbName + "?sslmode=disable"
}

func superExec(ctx context.Context, stmts ...string) error {
	super, err := pgx.Connect(ctx, superURL)
	if err != nil {
		return err
	}
	defer super.Close(ctx)
	for _, stmt := range stmts {
		if _, err := super.Exec(ctx, stmt); err != nil {
			return err
		}
	}
	return nil
}

func buildTemplate() error {
	ctx := context.Background()
	superURL = os.Getenv("TEST_DATABASE_URL")
	if strings.HasSuffix(strings.SplitN(superURL, "?", 2)[0], "/apparule") {
		return fmt.Errorf("TEST_DATABASE_URL names the local stack's apparule database: tests never write there")
	}
	if superURL == "" {
		port, err := freePort()
		if err != nil {
			return err
		}
		if embeddedDir, err = os.MkdirTemp("", "apparule-service-pg-"); err != nil {
			return err
		}
		pg := embeddedpostgres.NewDatabase(embeddedpostgres.DefaultConfig().Port(port).
			RuntimePath(filepath.Join(embeddedDir, "run")).DataPath(filepath.Join(embeddedDir, "data")).StartTimeout(2 * time.Minute))
		if err := pg.Start(); err != nil {
			return fmt.Errorf("embedded postgres: %w", err)
		}
		embedded = pg
		superURL = fmt.Sprintf("postgres://postgres:postgres@127.0.0.1:%d/postgres?sslmode=disable", port)
	}

	templateName = fmt.Sprintf("apparule_template_%d", time.Now().UnixNano())
	if err := superExec(ctx,
		`DO $$ BEGIN IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'apparule_app') THEN
			CREATE ROLE apparule_app LOGIN PASSWORD 'app' NOSUPERUSER NOBYPASSRLS; END IF; END $$`,
		`CREATE DATABASE `+templateName+` OWNER apparule_app`,
	); err != nil {
		return err
	}

	pool, err := pgxpool.New(ctx, appURL(templateName))
	if err != nil {
		return err
	}
	// A template cannot be copied while a connection to it is open.
	defer pool.Close()
	return migrations.Apply(ctx, pool)
}

func setup(t *testing.T) *env {
	if testing.Short() {
		t.Skip("integration test")
	}
	ctx := context.Background()
	templateOnce.Do(func() { templateErr = buildTemplate() })
	if templateErr != nil {
		t.Fatal(templateErr)
	}

	dbName := fmt.Sprintf("apparule_test_%d", time.Now().UnixNano())
	if err := superExec(ctx, `CREATE DATABASE `+dbName+` TEMPLATE `+templateName+` OWNER apparule_app`); err != nil {
		t.Fatal(err)
	}

	// The staging pool is one connection (pool_max_conns=1): a code path that holds a
	// connection while it acquires another waits on itself, so the tests run on one too.
	pool, err := pgxpool.New(ctx, appURL(dbName)+"&pool_max_conns=1")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		pool.Close()
		if embedded == nil {
			_ = superExec(context.Background(), `DROP DATABASE IF EXISTS `+dbName+` WITH (FORCE)`)
		}
	})
	db := &repository.DB{Pool: pool}

	_, key, _ := ed25519.GenerateKey(rand.Reader)
	contract, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	cfg := &config.Config{UploadsURL: "/api/v1/uploads", Paystack: config.Paystack{SecretKey: paystackSecret, PublicKey: "pk_test"},
		Limits: config.Limits{ImageMaxBytes: 10 << 20, UploadBytesDay: 100 << 20, CapturesPerMin: 10, CapturesPerDay: 100,
			SocialPerMin: 60, PublicReadsPerMin: 120, CommentsPerMin: 10, RequestsPerDay: 20, OpenRequests: 10, PostsPerDay: 20,
			ProcessingResend: time.Minute, ProcessingFail: 3 * time.Minute, RefusalsPerHour: 5, RefusalPause: time.Hour}}
	store := &memStore{objects: map[string][]byte{}}
	store.probe = func(op string) {
		if n := pool.Stat().AcquiredConns(); n != 0 {
			t.Errorf("storage %s while %d pooled connection(s) are held (the staging pool has one)", op, n)
		}
	}
	// No test reaches Paystack: a hosted page that cannot be made is skipped,
	// and the bank list is the fixture of paystackBankList.
	noPaystack := &http.Client{Transport: verificationRoundTripper(func(r *http.Request) (*http.Response, error) {
		if r.Method == http.MethodGet && r.URL.Path == "/bank" {
			return paystackBankList(r), nil
		}
		return nil, errors.New("Paystack is not reachable in tests")
	})}
	return &env{db: db, store: store, contract: contract, s: &service.Services{
		DB: db, Store: store, Tickets: ticket.NewSigner("test", key, 5*time.Minute), Config: cfg, Now: time.Now, PaystackHTTPClient: noPaystack}}
}

func (e *env) signIn(t *testing.T, uid, email string) *service.Principal {
	id, err := e.s.SignInGoogle(context.Background(), &auth.Identity{Sub: uid, Email: email, Name: strings.Split(email, "@")[0]})
	if err != nil {
		t.Fatal(err)
	}
	p, err := e.s.ResolveSession(context.Background(), &auth.Claims{RegisteredClaims: jwt.RegisteredClaims{Subject: id}})
	if err != nil {
		t.Fatal(err)
	}
	return p
}

// refresh reloads the principal (designer id, KYC) after changes.
func (e *env) refresh(t *testing.T, p *service.Principal) *service.Principal {
	var out *service.Principal
	if err := e.db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		var err error
		out, err = repository.LoadPrincipal(context.Background(), tx, p.AccountID)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	return out
}

// outbox returns unsent payloads for an event, each validated against the
// contract, and marks them sent.
func (e *env) outbox(t *testing.T, event string) []map[string]any {
	var out []map[string]any
	err := e.db.AsSystem(context.Background(), func(tx pgx.Tx) error {
		rows, err := tx.Query(context.Background(), `UPDATE outbox SET published_at = now()
			WHERE event = $1 AND published_at IS NULL RETURNING payload`, event)
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var raw []byte
			if err := rows.Scan(&raw); err != nil {
				return err
			}
			if err := e.contract.Validate(event, raw); err != nil {
				t.Errorf("outbox %s violates the contract: %v\n%s", event, err, raw)
			}
			var m map[string]any
			_ = json.Unmarshal(raw, &m)
			out = append(out, m)
		}
		return rows.Err()
	})
	if err != nil {
		t.Fatal(err)
	}
	return out
}

// deliver validates a message for a consumer and hands it over.
func (e *env) deliver(t *testing.T, event string, data any, handler kafka.Handler) {
	e.deliverAs(t, event, "", data, handler)
}

// deliverAs is deliver for a message carrying a request_id.
func (e *env) deliverAs(t *testing.T, event, requestID string, data any, handler kafka.Handler) {
	raw, err := json.Marshal(data)
	if err != nil {
		t.Fatal(err)
	}
	if err := e.contract.Validate(event, raw); err != nil {
		t.Fatalf("test message for %s violates the contract: %v\n%s", event, err, raw)
	}
	if err := handler(kafka.WithRequestID(context.Background(), requestID), raw); err != nil {
		t.Fatalf("%s handler: %v", event, err)
	}
}

// system runs a query as the system and fails the test on error.
func (e *env) system(t *testing.T, fn func(ctx context.Context, tx pgx.Tx) error) {
	ctx := context.Background()
	if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error { return fn(ctx, tx) }); err != nil {
		t.Fatal(err)
	}
}

func claimsOf(t *testing.T, raw string) ticket.Claims {
	parts := strings.Split(raw, ".")
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	if err != nil {
		t.Fatal(err)
	}
	var c ticket.Claims
	if err := json.Unmarshal(payload, &c); err != nil {
		t.Fatal(err)
	}
	return c
}

func image(key string) map[string]any {
	return map[string]any{"object": map[string]any{"bucket": "test", "key": key, "size": 600_000}, "width": 1536, "height": 2048}
}

func ready(e *env, t *testing.T, p *service.Principal) {
	ctx := context.Background()
	for _, d := range []string{"tos", "privacy"} {
		if _, err := e.s.RecordConsent(ctx, p, d, "2026-07"); err != nil {
			t.Fatal(err)
		}
	}
	tmpl := "women"
	if _, err := e.s.UpdateMe(ctx, p, service.MePatch{MeasurementTemplate: &tmpl, TemplateSet: true}); err != nil {
		t.Fatal(err)
	}
}

func code(err error) string {
	var apiErr *service.Error
	if errors.As(err, &apiErr) {
		return apiErr.Code
	}
	if errors.Is(err, repository.ErrNotFound) {
		return "not_found"
	}
	if err != nil {
		return err.Error()
	}
	return ""
}

func TestCaptureFlow(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	kiki := e.signIn(t, "uid-kiki", "kiki@example.com")

	// Consent and the template gate come first (flows/vault.md).
	if _, err := e.s.CreateCapture(ctx, kiki, 168, nil, ""); code(err) != "consent_required" {
		t.Fatalf("want consent_required, got %v", err)
	}
	for _, d := range []string{"tos", "privacy"} {
		if _, err := e.s.RecordConsent(ctx, kiki, d, "2026-07"); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := e.s.CreateCapture(ctx, kiki, 168, nil, ""); code(err) != "template_required" {
		t.Fatalf("want template_required, got %v", err)
	}
	tmpl := "women"
	if _, err := e.s.UpdateMe(ctx, kiki, service.MePatch{MeasurementTemplate: &tmpl, TemplateSet: true}); err != nil {
		t.Fatal(err)
	}

	started, err := e.s.CreateCapture(ctx, kiki, 168, nil, "key-1")
	if err != nil {
		t.Fatal(err)
	}
	again, err := e.s.CreateCapture(ctx, kiki, 168, nil, "key-1")
	if err != nil || again.ID != started.ID {
		t.Fatalf("retried create must return the same session: %v %s %s", err, again.ID, started.ID)
	}
	if started.Status != "awaiting_upload" || started.Upload.MaxFiles != 2 {
		t.Fatalf("started: %+v", started)
	}
	first := claimsOf(t, started.Upload.Ticket)
	if first.Target.ID != started.ID || len(first.Poses) != 2 {
		t.Fatalf("ticket claims: %+v", first)
	}

	// The gateway stored both poses.
	upload := func(jti string, poses map[string]any) {
		e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": jti, "account_id": kiki.AccountID,
			"session_id": started.ID, "poses": poses}, e.s.OnCaptureUploaded)
	}
	front, side := "apparule/test/tmp/capture/s/1/front.jpg", "apparule/test/tmp/capture/s/1/side.jpg"
	e.store.objects[front], e.store.objects[side] = []byte("f"), []byte("s")
	upload(first.JTI, map[string]any{"front": image(front), "side": image(side)})
	readyMsgs := e.outbox(t, kafka.EventCaptureReady)
	if len(readyMsgs) != 1 || readyMsgs[0]["attempt"].(float64) != 1 || len(readyMsgs[0]["measures"].([]any)) != 18 {
		t.Fatalf("capture.ready: %+v", readyMsgs)
	}
	// Single use: a replayed upload changes nothing.
	upload(first.JTI, map[string]any{"front": image(front), "side": image(side)})
	if n := len(e.outbox(t, kafka.EventCaptureReady)); n != 0 {
		t.Fatalf("replayed ticket queued %d more captures", n)
	}

	// The side pose fails QC; the front is kept.
	e.deliver(t, kafka.EventCaptureMeasured, map[string]any{"session_id": started.ID, "attempt": 1, "status": "failed_qc",
		"method": "mediapipe_2d_v2", "thresholds_version": "qc-test", "poses": map[string]string{"front": "accepted", "side": "failed"},
		"qc": map[string]string{"code": "not_side_profile", "pose": "side"}}, e.s.OnCaptureMeasured)
	s, err := e.s.Session(ctx, kiki, started.ID)
	if err != nil || s.Status != "failed_qc" || s.QC == nil || s.QC.Guidance != "Turn your right side to the camera" || s.Poses["front"] != "accepted" {
		t.Fatalf("after failed_qc: %v %+v", err, s)
	}
	if _, err := e.s.RetakeTicket(ctx, kiki, started.ID, "front"); code(err) != "pose_accepted" {
		t.Fatalf("an accepted pose can't be retaken: %v", err)
	}
	retake, err := e.s.RetakeTicket(ctx, kiki, started.ID, "side")
	if err != nil || retake.Upload.MaxFiles != 1 {
		t.Fatalf("retake: %v %+v", err, retake)
	}
	side2 := "apparule/test/tmp/capture/s/2/side.jpg"
	e.store.objects[side2] = []byte("s2")
	upload(claimsOf(t, retake.Upload.Ticket).JTI, map[string]any{"side": image(side2)})
	readyMsgs = e.outbox(t, kafka.EventCaptureReady)
	poses := readyMsgs[0]["poses"].(map[string]any)
	if readyMsgs[0]["attempt"].(float64) != 2 || poses["front"].(map[string]any)["object"].(map[string]any)["key"] != front ||
		poses["side"].(map[string]any)["object"].(map[string]any)["key"] != side2 {
		t.Fatalf("retake capture.ready: %+v", readyMsgs[0])
	}
	if _, ok := e.store.objects[side]; ok {
		t.Fatal("the replaced side image should be deleted")
	}

	// A stale result for attempt 1 is ignored; attempt 2 measures.
	measured := func(attempt int) map[string]any {
		return map[string]any{"session_id": started.ID, "attempt": attempt, "status": "measured", "method": "anny_fit_v1",
			"thresholds_version": "qc-test", "poses": map[string]string{"front": "accepted", "side": "accepted"},
			"measurements": []map[string]any{{"name": "bust", "value_cm": 91.24, "confidence": 0.74}, {"name": "waist", "value_cm": 74.8, "confidence": 0.71}},
			"meta":         map[string]any{"height_suspect": false, "ms": 1800}}
	}
	e.deliver(t, kafka.EventCaptureMeasured, measured(1), e.s.OnCaptureMeasured)
	if s, _ := e.s.Session(ctx, kiki, started.ID); s.Status != "processing" {
		t.Fatalf("a stale attempt must not apply: %s", s.Status)
	}
	e.deliver(t, kafka.EventCaptureMeasured, measured(2), e.s.OnCaptureMeasured)
	s, _ = e.s.Session(ctx, kiki, started.ID)
	if s.Status != "pending_save" || s.Method != "anny_fit_v1" || len(s.Measurements) != 2 || s.Measurements[0].ValueCM != 91.2 {
		t.Fatalf("measured: %+v", s)
	}
	// One silent push per result: the failed check, then the measurements.
	if n := len(e.outbox(t, kafka.EventNotificationsCreated)); n != 2 {
		t.Fatalf("want two capture-result pushes, got %d", n)
	}

	// Another account sees nothing (S-11 RLS).
	other := e.signIn(t, "uid-other", "other@example.com")
	if _, err := e.s.Session(ctx, other, started.ID); code(err) != "not_found" {
		t.Fatalf("cross-account read: %v", err)
	}
	if err := e.s.DeleteSession(ctx, other, started.ID); code(err) != "not_found" {
		t.Fatalf("cross-account delete: %v", err)
	}

	// Save moves both images to captures/ with a 30-day clock.
	saved, err := e.s.SaveSession(ctx, kiki, started.ID)
	if err != nil || saved.Status != "complete" {
		t.Fatalf("save: %v %+v", err, saved)
	}
	for _, k := range []string{front, side2} {
		if _, ok := e.store.objects[k]; ok {
			t.Fatalf("tmp image %s should be gone after save", k)
		}
	}
	confirmed := 0
	for k := range e.store.objects {
		if strings.Contains(k, "/captures/") {
			confirmed++
		}
	}
	if confirmed != 2 {
		t.Fatalf("want 2 confirmed images, have %d", confirmed)
	}
	list, err := e.s.Sessions(ctx, kiki, service.Paging{Limit: 50})
	if err != nil || len(fmt.Sprint(list)) == 0 {
		t.Fatal(err)
	}

	// Corrections append; the export is a signed URL.
	if _, err := e.s.AppendCorrections(ctx, kiki, started.ID, []service.ManualInput{{Name: "waist", ValueCM: 76}}); err != nil {
		t.Fatal(err)
	}
	exp, err := e.s.ExportSession(ctx, kiki, started.ID, "pdf")
	if err != nil || !strings.HasPrefix(exp.URL, "https://signed.test/apparule/test/exports/") {
		t.Fatalf("export: %v %+v", err, exp)
	}
}

func TestAnUnreadableCaptureCanBeRetakenOnEitherPose(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	kiki := e.signIn(t, "uid-kiki", "kiki@example.com")
	for _, d := range []string{"tos", "privacy"} {
		if _, err := e.s.RecordConsent(ctx, kiki, d, "2026-07"); err != nil {
			t.Fatal(err)
		}
	}
	tmpl := "women"
	if _, err := e.s.UpdateMe(ctx, kiki, service.MePatch{MeasurementTemplate: &tmpl, TemplateSet: true}); err != nil {
		t.Fatal(err)
	}
	started, err := e.s.CreateCapture(ctx, kiki, 168, nil, "key-unreadable")
	if err != nil {
		t.Fatal(err)
	}
	upload := func(jti string, poses map[string]any) {
		e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": jti, "account_id": kiki.AccountID,
			"session_id": started.ID, "poses": poses}, e.s.OnCaptureUploaded)
	}
	front, side := "apparule/test/tmp/capture/u/1/front.jpg", "apparule/test/tmp/capture/u/1/side.jpg"
	e.store.objects[front], e.store.objects[side] = []byte("f"), []byte("s")
	upload(claimsOf(t, started.Upload.Ticket).JTI, map[string]any{"front": image(front), "side": image(side)})
	e.outbox(t, kafka.EventCaptureReady)

	// The estimator refuses the capture: both photos are failed, the code is not_measurable.
	e.deliver(t, kafka.EventCaptureMeasured, map[string]any{"session_id": started.ID, "attempt": 1, "status": "failed_qc",
		"method": "anny_fit_v1", "thresholds_version": "qc-test", "poses": map[string]string{"front": "failed", "side": "failed"},
		"qc": map[string]string{"code": "not_measurable", "pose": "front"}}, e.s.OnCaptureMeasured)
	s, err := e.s.Session(ctx, kiki, started.ID)
	const want = "We couldn't read your measurements — retake in fitted clothes, arms slightly away, plain background"
	if err != nil || s.Status != "failed_qc" || s.QC == nil || s.QC.Code != "not_measurable" || s.QC.Guidance != want ||
		s.Poses["front"] != "failed" || s.Poses["side"] != "failed" {
		t.Fatalf("after not_measurable: %v %+v", err, s)
	}

	// Either photo can be retaken, and the other one is kept for the new attempt.
	for _, pose := range []string{"side", "front"} {
		retake, err := e.s.RetakeTicket(ctx, kiki, started.ID, pose)
		if err != nil || retake.Upload.MaxFiles != 1 {
			t.Fatalf("retake %s: %v %+v", pose, err, retake)
		}
	}
	retake, err := e.s.RetakeTicket(ctx, kiki, started.ID, "front")
	if err != nil {
		t.Fatal(err)
	}
	front2 := "apparule/test/tmp/capture/u/2/front.jpg"
	e.store.objects[front2] = []byte("f2")
	upload(claimsOf(t, retake.Upload.Ticket).JTI, map[string]any{"front": image(front2)})
	ready := e.outbox(t, kafka.EventCaptureReady)
	poses := ready[0]["poses"].(map[string]any)
	if len(ready) != 1 || ready[0]["attempt"].(float64) != 2 || poses["front"].(map[string]any)["object"].(map[string]any)["key"] != front2 ||
		poses["side"].(map[string]any)["object"].(map[string]any)["key"] != side {
		t.Fatalf("retake capture.ready: %+v", ready)
	}
}

func TestCaptureSweeps(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	kiki := e.signIn(t, "uid-kiki", "kiki@example.com")
	ready(e, t, kiki)
	started, err := e.s.CreateCapture(ctx, kiki, 170, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	front, side := "apparule/test/tmp/a/front.jpg", "apparule/test/tmp/a/side.jpg"
	e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": claimsOf(t, started.Upload.Ticket).JTI,
		"account_id": kiki.AccountID, "session_id": started.ID, "poses": map[string]any{"front": image(front), "side": image(side)}},
		e.s.OnCaptureUploaded)
	e.outbox(t, kafka.EventCaptureReady)

	// Overdue: re-sent once (X-11), then failed as pipeline_busy.
	age := func(d time.Duration) {
		if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `UPDATE measurement_session SET processing_since = now() - make_interval(secs => $2) WHERE id = $1`,
				started.ID, d.Seconds())
			return err
		}); err != nil {
			t.Fatal(err)
		}
	}
	age(90 * time.Second)
	if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error { return e.s.ResendCapture(ctx, tx, started.ID) }); err != nil {
		t.Fatal(err)
	}
	if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error { return e.s.ResendCapture(ctx, tx, started.ID) }); err != nil {
		t.Fatal(err)
	}
	if n := len(e.outbox(t, kafka.EventCaptureReady)); n != 1 {
		t.Fatalf("want exactly one re-send, got %d", n)
	}
	// The re-send keeps the request_id, so a result to either copy counts once.
	var requestIDs []string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		rows, err := tx.Query(ctx, `SELECT request_id FROM outbox WHERE event = $1 ORDER BY id`, kafka.EventCaptureReady)
		if err != nil {
			return err
		}
		requestIDs, err = pgx.CollectRows(rows, pgx.RowTo[string])
		return err
	})
	if len(requestIDs) != 2 || requestIDs[0] != started.ID+":1" || requestIDs[1] != requestIDs[0] {
		t.Fatalf("capture.ready request ids: %v", requestIDs)
	}

	// A result common can't store after retries fails the attempt.
	raw, _ := json.Marshal(map[string]any{"session_id": started.ID, "attempt": 1})
	if err := e.s.OnCaptureMeasuredFailed(ctx, raw, errors.New("database away")); err != nil {
		t.Fatal(err)
	}
	if s, err := e.s.Session(ctx, kiki, started.ID); err != nil || s.Status != "failed" || s.ErrorCode == nil || *s.ErrorCode != "pipeline_error" {
		t.Fatalf("after a failed result: %v %+v", err, s)
	}
}

func TestFirstResultWins(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	kiki := e.signIn(t, "uid-kiki", "kiki@example.com")
	ready(e, t, kiki)
	started, err := e.s.CreateCapture(ctx, kiki, 170, nil, "")
	if err != nil {
		t.Fatal(err)
	}
	e.deliver(t, kafka.EventCaptureUploaded, map[string]any{"ticket_id": claimsOf(t, started.Upload.Ticket).JTI,
		"account_id": kiki.AccountID, "session_id": started.ID,
		"poses": map[string]any{"front": image("apparule/test/tmp/b/front.jpg"), "side": image("apparule/test/tmp/b/side.jpg")}},
		e.s.OnCaptureUploaded)
	result := func(status string) map[string]any {
		r := map[string]any{"session_id": started.ID, "attempt": 1, "status": status, "method": "mediapipe_2d_v2",
			"thresholds_version": "qc-test", "poses": map[string]string{}}
		if status == "failed" {
			r["error_code"] = "pipeline_error"
		} else {
			r["poses"] = map[string]string{"front": "accepted", "side": "accepted"}
			r["measurements"] = []map[string]any{{"name": "bust", "value_cm": 91.2, "confidence": 0.7}}
		}
		return r
	}
	requestID := started.ID + ":1"
	e.deliverAs(t, kafka.EventCaptureMeasured, requestID, result("failed"), e.s.OnCaptureMeasured)
	// A later result for the same request (a re-sent copy measured) is ignored.
	if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE measurement_session SET status = 'processing' WHERE id = $1`, started.ID)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	e.deliverAs(t, kafka.EventCaptureMeasured, requestID, result("measured"), e.s.OnCaptureMeasured)
	if s, _ := e.s.Session(ctx, kiki, started.ID); s.Status != "processing" || len(s.Measurements) != 0 {
		t.Fatalf("a second result for one request must not apply: %+v", s)
	}
}

func TestCommissionMoneyFlow(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-ada", "ada@example.com")
	customer := e.signIn(t, "uid-kiki", "kiki@example.com")
	ready(e, t, customer)

	if _, err := e.s.EnableDesigner(ctx, designer, "Ada Designs", "Bespoke · Lagos"); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)

	// Post media: create-then-upload, then publish.
	batch, err := e.s.StartPostMedia(ctx, designer, 1)
	if err != nil {
		t.Fatal(err)
	}
	mediaKey := "apparule/test/tmp/post_media/b/1/0.jpg"
	e.store.objects[mediaKey] = []byte("img")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": claimsOf(t, batch.Upload.Ticket).JTI, "account_id": designer.AccountID,
		"target": map[string]string{"kind": "post_media", "id": batch.ID}, "images": []any{image(mediaKey)}}, e.s.OnMediaUploaded)
	got, err := e.s.MediaBatch(ctx, designer, batch.ID)
	if err != nil || got.Status != "ready" || len(got.Items) != 1 {
		t.Fatalf("batch: %v %+v", err, got)
	}
	price := int64(4_500_000)
	post, err := e.s.CreatePost(ctx, designer, service.PostInput{Caption: "Ankara wrap gown — made to measure", StyleTags: []string{"Ankara"},
		Price: &service.PriceInput{AmountMinor: price, Currency: "NGN"}, Media: []struct {
			MediaID string `json:"media_id"`
			URL     string `json:"url"`
			AltText string `json:"alt_text"`
		}{{URL: "/api/v1/media/" + got.Items[0].ID}}})
	if err != nil {
		t.Fatal(err)
	}
	if post.Media[0].AltText != "Outfit by Ada Designs" || !strings.HasPrefix(post.Media[0].URL, "https://signed.test/apparule/test/media/") {
		t.Fatalf("post media: %+v", post.Media)
	}

	// The customer measures manually, follows, and sees the post in the feed.
	sess, err := e.s.CreateManualSession(ctx, customer, []service.ManualInput{{Name: "bust", ValueCM: 92}, {Name: "waist", ValueCM: 74}}, "")
	if err != nil {
		t.Fatal(err)
	}
	if err := e.s.SetFollow(ctx, customer, designer.Username, true); err != nil {
		t.Fatal(err)
	}
	feed, err := e.s.Feed(ctx, customer, "following", "", 10)
	if err != nil || len(feed.Items) != 1 || feed.Items[0].ID != post.ID {
		t.Fatalf("feed: %v %+v", err, feed)
	}
	if err := e.s.SetLike(ctx, customer, post.ID, true); err != nil {
		t.Fatal(err)
	}
	if err := e.s.SetLike(ctx, customer, post.ID, true); err != nil {
		t.Fatal(err)
	}
	if p, _ := e.s.Post(ctx, customer, post.ID); p.LikeCount != 1 || !p.Liked {
		t.Fatalf("idempotent like: %+v", p)
	}

	delivery := map[string]string{"recipient_name": "Kiki", "phone": "+2348000000000", "line1": "1 Allen Ave", "city": "Ikeja", "state": "Lagos", "country": "NG"}
	var in service.RequestInput
	raw, _ := json.Marshal(map[string]any{"session_id": sess.ID, "notes": "Floor length", "delivery": delivery})
	_ = json.Unmarshal(raw, &in)

	// A-2: no requests before the designer's KYC is verified.
	if _, err := e.s.CreateRequest(ctx, customer, post.ID, in); code(err) != "post_unavailable" {
		t.Fatalf("want post_unavailable, got %v", err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET profile_location = '{"city":"Ikeja","state":"Lagos","country":"NG"}' WHERE id = $1`, designer.AccountID)
		return err
	})
	pa, err := e.s.SubmitPayoutAccount(ctx, designer, "058", "0123456789")
	if err != nil || pa.KYCState != "pending" {
		t.Fatalf("payout account: %v %+v", err, pa)
	}
	recip := e.outbox(t, kafka.EventPayoutsRecipient)
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": uuid.NewString(), "kind": "recipient_verified",
		"designer_id": recip[0]["designer_id"], "attempt_id": recip[0]["attempt_id"],
		"recipient": map[string]string{"recipient_code": "RCP_test", "account_name": "ADA DESIGNS", "bank_name": "GTBank", "last4": "6789"}},
		e.s.OnPaymentOutcome)

	order, err := e.s.CreateRequest(ctx, customer, post.ID, in)
	if err != nil {
		t.Fatal(err)
	}
	if order.Snapshot.Values.Measurements[0].ValueCM != 92 || order.Status != "requested" {
		t.Fatalf("order: %+v", order)
	}
	if _, err := e.s.CreateRequest(ctx, customer, post.ID, in); code(err) != "duplicate_request" {
		t.Fatalf("want duplicate_request, got %v", err)
	}
	// Party only (RLS): a third account reads not_found.
	stranger := e.signIn(t, "uid-x", "x@example.com")
	if _, err := e.s.Order(ctx, stranger, order.ID); code(err) != "not_found" {
		t.Fatalf("stranger read: %v", err)
	}

	// An attachment moves out of tmp/ with no connection held, and the thread
	// lists it signed.
	att, err := e.s.StartAttachment(ctx, customer, order.ID, 0)
	if err != nil {
		t.Fatal(err)
	}
	attKey := "apparule/test/tmp/attachment/b/1/0.jpg"
	e.store.objects[attKey] = []byte("img")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": claimsOf(t, att.Upload.Ticket).JTI, "account_id": customer.AccountID,
		"target": map[string]string{"kind": "attachment", "id": att.ID}, "images": []any{image(attKey)}}, e.s.OnMediaUploaded)
	attBatch, err := e.s.MediaBatch(ctx, customer, att.ID)
	if err != nil || len(attBatch.Items) != 1 {
		t.Fatalf("attachment batch: %v %+v", err, attBatch)
	}
	attURL := "/api/v1/media/" + attBatch.Items[0].ID
	msg, err := e.s.AddMessage(ctx, customer, order.ID, service.ThreadInput{Body: "See the sleeve", ImageURL: &attURL})
	if err != nil || msg.ImageURL == nil || !strings.HasPrefix(*msg.ImageURL, "https://signed.test/apparule/test/attachments/"+order.ID+"/") {
		t.Fatalf("attachment message: %v %+v", err, msg)
	}
	if _, ok := e.store.objects[attKey]; ok {
		t.Fatal("the tmp attachment should be gone after the message is posted")
	}
	thread, err := e.s.Messages(ctx, designer, order.ID, service.Paging{Limit: 50})
	threadJSON, _ := json.Marshal(thread)
	if err != nil || !strings.Contains(string(threadJSON), "https://signed.test/apparule/test/attachments/") {
		t.Fatalf("thread: %v %s", err, threadJSON)
	}

	// A message whose second transaction fails (the upload row vanished while
	// the image was copying) leaves no copy behind.
	att2, err := e.s.StartAttachment(ctx, customer, order.ID, 0)
	if err != nil {
		t.Fatal(err)
	}
	att2Key := "apparule/test/tmp/attachment/b/2/0.jpg"
	e.store.objects[att2Key] = []byte("img")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{"ticket_id": claimsOf(t, att2.Upload.Ticket).JTI, "account_id": customer.AccountID,
		"target": map[string]string{"kind": "attachment", "id": att2.ID}, "images": []any{image(att2Key)}}, e.s.OnMediaUploaded)
	att2Batch, _ := e.s.MediaBatch(ctx, customer, att2.ID)
	att2URL := "/api/v1/media/" + att2Batch.Items[0].ID
	before := len(e.store.objects)
	e.onFirstCopy(func() {
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			_, err := tx.Exec(ctx, `DELETE FROM media WHERE id::text = $1`, att2Batch.Items[0].ID)
			return err
		})
	})
	if _, err := e.s.AddMessage(ctx, customer, order.ID, service.ThreadInput{Body: "Another", ImageURL: &att2URL}); err == nil {
		t.Fatal("a message naming a vanished upload must fail")
	}
	if len(e.store.objects) != before {
		t.Fatalf("a failed message left %d object(s) behind", len(e.store.objects)-before)
	}

	if _, err := e.s.Quote(ctx, designer, order.ID, 4_500_000, "2026-11-30"); err != nil {
		t.Fatal(err)
	}
	paid, err := e.s.Pay(ctx, customer, order.ID)
	if err != nil || paid.Checkout == nil || paid.Status != "quoted" {
		t.Fatalf("pay starts a checkout, not a transition: %v %+v", err, paid)
	}
	// Once a checkout started, the quote it was started for can't change.
	if _, err := e.s.Quote(ctx, designer, order.ID, 4_000_000, "2026-11-30"); code(err) != "payment_in_progress" {
		t.Fatalf("want payment_in_progress, got %v", err)
	}
	// Every checkout gets its own reference.
	retried, err := e.s.Pay(ctx, customer, order.ID)
	if err != nil || retried.Checkout.Reference == paid.Checkout.Reference {
		t.Fatalf("a second checkout needs a new reference: %v %+v", err, retried.Checkout)
	}

	// A signed success webhook without a transaction ID is retained and
	// rejected. Redelivery of its exact body is deduplicated; a later valid
	// event for the charge remains eligible for settlement.
	malformedBody := []byte(fmt.Sprintf(`{"event":"charge.success","data":{"reference":%q,"amount":4500000,"currency":"NGN","status":"success"}}`, paid.Checkout.Reference))
	malformedMAC := hmac.New(sha512.New, []byte(paystackSecret))
	_, _ = malformedMAC.Write(malformedBody)
	malformedSignature := hex.EncodeToString(malformedMAC.Sum(nil))
	for range 2 {
		if err := e.s.ReceiveWebhook(ctx, malformedBody, malformedSignature); err != nil {
			t.Fatal(err)
		}
	}
	malformedEvents := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(malformedEvents) != 1 {
		t.Fatalf("malformed webhook should be preserved once for investigation, got %d events", len(malformedEvents))
	}
	malformedEventID := malformedEvents[0]["provider_event_id"].(string)
	malformedOutcomeID := uuid.NewSHA1(uuid.MustParse("6f1c3a2e-9b4d-4e8f-a1c7-3d5b2e9f0a41"), []byte("charge_rejected:"+malformedEventID)).String()
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{
		"outcome_id": malformedOutcomeID, "kind": "charge_rejected", "request_id": order.ID,
		"provider_event_id": malformedEventID, "reference": paid.Checkout.Reference, "reason": "invalid_transaction_id",
	}, e.s.OnPaymentOutcome)
	stillPending, err := e.s.Order(ctx, customer, order.ID)
	if err != nil || stillPending.Status != "quoted" || stillPending.Payment == nil || stillPending.Payment.State != "pending" {
		t.Fatalf("malformed successful webhook changed the pending payment: err=%v order=%+v", err, stillPending)
	}

	// Paystack's webhook: verified, stored, handed to commerce once. The
	// current checkout reference still finds the order.
	body := []byte(fmt.Sprintf(`{"event":"charge.success","data":{"id":4099260516,"reference":%q,"amount":4500000,"currency":"NGN","status":"success"}}`,
		retried.Checkout.Reference))
	mac := hmac.New(sha512.New, []byte(paystackSecret))
	mac.Write(body)
	sig := hex.EncodeToString(mac.Sum(nil))
	if err := e.s.ReceiveWebhook(ctx, body, "bad"); !errors.Is(err, service.ErrBadSignature) {
		t.Fatalf("bad signature: %v", err)
	}
	for range 2 {
		if err := e.s.ReceiveWebhook(ctx, body, sig); err != nil {
			t.Fatal(err)
		}
	}
	events := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(events) != 1 || events[0]["order"].(map[string]any)["request_id"] != order.ID ||
		events[0]["order"].(map[string]any)["payment"].(map[string]any)["amount"].(float64) != 4_500_000 {
		t.Fatalf("provider events: %+v", events)
	}

	settle := map[string]any{"outcome_id": uuid.NewString(), "kind": "charge_settled", "request_id": order.ID,
		"provider_event_id": events[0]["provider_event_id"], "reference": retried.Checkout.Reference, "provider_ref": "4099260516",
		"amount": map[string]any{"amount": 4_500_000, "currency": "NGN"}, "fee": map[string]any{"amount": 450_000, "currency": "NGN"},
		"ledger": []map[string]any{{"account": "escrow", "amount": 4_500_000}, {"account": "customer_funds", "amount": -4_500_000}}}
	e.deliver(t, kafka.EventPaymentsOutcome, settle, e.s.OnPaymentOutcome)
	e.deliver(t, kafka.EventPaymentsOutcome, settle, e.s.OnPaymentOutcome) // redelivered: stored once
	o, _ := e.s.Order(ctx, customer, order.ID)
	if o.Status != "paid" || o.Payment == nil || o.Payment.State != "held" || o.Payment.PlatformFeeCents != 450_000 {
		t.Fatalf("after settlement: %+v", o)
	}

	// A second charge for the order (another checkout paid too) books no
	// escrow; it is flagged for a refund.
	escrow := func() int64 {
		var n int64
		e.system(t, func(ctx context.Context, tx pgx.Tx) error {
			var err error
			n, err = repository.LedgerBalance(ctx, tx, "escrow")
			return err
		})
		return n
	}
	second := map[string]any{}
	for k, v := range settle {
		second[k] = v
	}
	second["outcome_id"], second["reference"], second["provider_ref"] = uuid.NewString(), paid.Checkout.Reference, "4099260999"
	e.deliver(t, kafka.EventPaymentsOutcome, second, e.s.OnPaymentOutcome)
	if n := escrow(); n != 4_500_000 {
		t.Fatalf("a second charge must not book escrow: escrow is %d", n)
	}
	var attention *string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT attention FROM payment_outcome WHERE outcome_id = $1`, second["outcome_id"]).Scan(&attention)
	})
	if attention == nil || *attention != "refund_needed" {
		t.Fatalf("the second charge needs a refund: %v", attention)
	}

	for _, step := range []string{"in_progress", "shipped"} {
		if _, err := e.s.SetStatus(ctx, designer, order.ID, step, nil, nil); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := e.s.ConfirmDelivery(ctx, customer, order.ID); err != nil {
		t.Fatal(err)
	}
	var delivered map[string]any
	for _, tr := range e.outbox(t, kafka.EventOrdersTransition) {
		if tr["to"] == "delivered" {
			delivered = tr
		}
	}
	if delivered == nil || delivered["payout_recipient"].(map[string]any)["recipient_code"] != "RCP_test" ||
		delivered["payment"].(map[string]any)["reference"] != retried.Checkout.Reference {
		t.Fatalf("delivered transition: %+v", delivered)
	}
	// The designer, not the customer who confirmed, hears about delivery.
	if list, err := e.s.Notifications(ctx, designer, service.Paging{Limit: 50}, ""); err != nil ||
		!strings.Contains(fmt.Sprint(list), "Order #"+order.OrderNumber+" was delivered; your payout is on its way") {
		t.Fatalf("designer notifications: %v %v", err, list)
	}
	if list, _ := e.s.Notifications(ctx, customer, service.Paging{Limit: 50}, ""); strings.Contains(fmt.Sprint(list), "delivered") {
		t.Fatalf("the customer confirmed delivery and needs no note of it: %v", list)
	}

	payoutRequest := uuid.NewString()
	e.deliverAs(t, kafka.EventPaymentsOutcome, payoutRequest, map[string]any{"outcome_id": uuid.NewString(), "kind": "payout_released", "request_id": order.ID,
		"transition_id": delivered["transition_id"], "provider_ref": "TRF_test", "amount": map[string]any{"amount": 4_050_000, "currency": "NGN"},
		"fee": map[string]any{"amount": 450_000, "currency": "NGN"},
		"ledger": []map[string]any{{"account": "escrow", "amount": -4_500_000}, {"account": "designer_payable", "amount": 4_050_000},
			{"account": "platform_fee", "amount": 450_000}}}, e.s.OnPaymentOutcome)
	// A later result for the same request is ignored: the first one won.
	e.deliverAs(t, kafka.EventPaymentsOutcome, payoutRequest, map[string]any{"outcome_id": uuid.NewString(), "kind": "payout_failed",
		"request_id": order.ID, "transition_id": delivered["transition_id"], "reason": "processing_failed"}, e.s.OnPaymentOutcome)
	var payoutState string
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT state FROM payout WHERE request_id = $1`, order.ID).Scan(&payoutState)
	})
	if payoutState != "paid" {
		t.Fatalf("the first result for a request wins: payout is %s", payoutState)
	}
	earn, err := e.s.Earnings(ctx, e.refresh(t, designer))
	if err != nil || earn.BalanceCents != 4_050_000 || len(earn.Transactions) != 2 {
		t.Fatalf("earnings: %v %+v", err, earn)
	}

	// The money invariant: escrow is empty once the payout is released.
	if err := e.db.AsSystem(ctx, func(tx pgx.Tx) error {
		escrow, err := repository.LedgerBalance(ctx, tx, "escrow")
		if err == nil && escrow != 0 {
			return fmt.Errorf("escrow should be 0, is %d", escrow)
		}
		return err
	}); err != nil {
		t.Fatal(err)
	}
	// Unbalanced lines are rejected at commit.
	err = e.db.AsSystem(ctx, func(tx pgx.Tx) error {
		id := uuid.NewString()
		if _, err := repository.RecordOutcome(ctx, tx, id, "mismatch", &order.ID, nil, nil, json.RawMessage(`{}`)); err != nil {
			return err
		}
		return repository.AppendLedger(ctx, tx, id, order.ID, "NGN", []repository.LedgerLine{{Account: "escrow", Amount: 1}})
	})
	if err == nil {
		t.Fatal("an unbalanced ledger movement must not commit")
	}

	// Notifications reached both parties and respect the visible kinds.
	list, err := e.s.Notifications(ctx, customer, service.Paging{Limit: 50}, "")
	if err != nil || !strings.Contains(fmt.Sprint(list), "Payment received") {
		t.Fatalf("customer notifications: %v %v", err, list)
	}
}

func TestInstanceRequestRequiresConsent(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	p := e.signIn(t, "uid-instance-consent", "instance-consent@example.com")
	h := &handler.Handlers{S: e.s}

	post := func() *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPost, "/api/v1/instance-requests", bytes.NewBufferString(`{"notes":"need a dedicated instance"}`))
		req.Header.Set("Content-Type", "application/json")
		req = req.WithContext(middleware.WithPrincipal(req.Context(), p))
		rec := httptest.NewRecorder()
		h.RequestInstance(rec, req)
		return rec
	}

	forbidden := post()
	if forbidden.Code != http.StatusForbidden {
		t.Fatalf("without consent: status=%d body=%s", forbidden.Code, forbidden.Body.String())
	}
	var forbiddenBody map[string]any
	if err := json.Unmarshal(forbidden.Body.Bytes(), &forbiddenBody); err != nil {
		t.Fatal(err)
	}
	if forbiddenBody["error"].(map[string]any)["code"] != "consent_required" {
		t.Fatalf("without consent: body=%s", forbidden.Body.String())
	}

	var count int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM instance_request WHERE account_id = $1`, p.AccountID).Scan(&count)
	})
	if count != 0 {
		t.Fatalf("without consent created %d instance requests", count)
	}

	for _, document := range []string{"tos", "privacy"} {
		if _, err := e.s.RecordConsent(ctx, p, document, "2026-07"); err != nil {
			t.Fatal(err)
		}
	}

	created := post()
	if created.Code != http.StatusCreated {
		t.Fatalf("after consent: status=%d body=%s", created.Code, created.Body.String())
	}

	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM instance_request WHERE account_id = $1`, p.AccountID).Scan(&count)
	})
	if count != 1 {
		t.Fatalf("after consent created %d instance requests, want 1", count)
	}
}

func TestBlocksHideContent(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	a := e.signIn(t, "uid-a", "a@example.com")
	b := e.signIn(t, "uid-b", "b@example.com")
	if _, err := e.s.EnableDesigner(ctx, b, "B", ""); err != nil {
		t.Fatal(err)
	}
	if err := e.s.SetBlock(ctx, a, b.Username, true); err != nil {
		t.Fatal(err)
	}
	if err := e.s.SetFollow(ctx, a, b.Username, true); code(err) != "not_found" {
		t.Fatalf("a blocked pair can't follow: %v", err)
	}
	if _, err := e.s.Profile(ctx, a, b.Username); code(err) != "not_found" {
		t.Fatalf("a blocked profile reads not_found: %v", err)
	}
}

// TestIdempotencyConflict verifies that reusing an idempotency key with a
// different payload returns 409 idempotency_conflict.
func TestIdempotencyConflict(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	p := e.signIn(t, "uid-idem", "idem@example.com")

	scope := "test/scope"
	key := "idem-key-1"
	payload1 := map[string]any{"notes": "first"}
	payload2 := map[string]any{"notes": "second"}

	_, err := service.Idempotent(ctx, e.s, p, scope, key, payload1,
		func() (string, error) { return "result1", nil })
	if err != nil {
		t.Fatalf("first idempotent call: %v", err)
	}

	_, err = service.Idempotent(ctx, e.s, p, scope, key, payload2,
		func() (string, error) { return "result2", nil })
	var apiErr *service.Error
	if !errors.As(err, &apiErr) || apiErr.Code != "idempotency_conflict" || apiErr.Status != http.StatusConflict {
		t.Fatalf("second idempotent call = %v, want 409 idempotency_conflict", err)
	}
}

// TestAccountHasActiveOrders verifies that account deletion is rejected with
// 409 account_has_active_orders when the account has non-terminal orders.
func TestAccountHasActiveOrders(t *testing.T) {
	e := setup(t)
	ctx := context.Background()

	// Customer places a request → non-terminal order.
	customer := e.signIn(t, "uid-cust", "cust@example.com")
	designer := e.signIn(t, "uid-des", "des@example.com")
	if _, err := e.s.EnableDesigner(ctx, designer, "Des", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)

	// Verify designer KYC so the post can accept requests.
	pa, err := e.s.SubmitPayoutAccount(ctx, designer, "058", "0123456789")
	if err != nil || pa.KYCState != "pending" {
		t.Fatalf("payout account: %v %+v", err, pa)
	}
	recip := e.outbox(t, kafka.EventPayoutsRecipient)
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{
		"outcome_id": uuid.NewString(), "kind": "recipient_verified",
		"designer_id": recip[0]["designer_id"], "attempt_id": recip[0]["attempt_id"],
		"recipient": map[string]string{"recipient_code": "RCP_test", "account_name": "DES DESIGNS", "bank_name": "GTBank", "last4": "6789"},
	}, e.s.OnPaymentOutcome)

	// Create a post with media (required for CreatePost).
	batch, err := e.s.StartPostMedia(ctx, designer, 1)
	if err != nil {
		t.Fatalf("start post media: %v", err)
	}
	mediaKey := "apparule/test/tmp/post_media/b/1/0.jpg"
	e.store.objects[mediaKey] = []byte("img")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{
		"ticket_id":  claimsOf(t, batch.Upload.Ticket).JTI,
		"account_id": designer.AccountID,
		"target":     map[string]string{"kind": "post_media", "id": batch.ID},
		"images":     []any{image(mediaKey)},
	}, e.s.OnMediaUploaded)
	got, err := e.s.MediaBatch(ctx, designer, batch.ID)
	if err != nil || len(got.Items) != 1 {
		t.Fatalf("media batch: %v %+v", err, got)
	}

	post, err := e.s.CreatePost(ctx, designer, service.PostInput{
		Caption:        "Test outfit",
		BasePriceCents: pricePtr(1000),
		Media: []struct {
			MediaID string `json:"media_id"`
			URL     string `json:"url"`
			AltText string `json:"alt_text"`
		}{{MediaID: got.Items[0].ID, URL: "/api/v1/media/" + got.Items[0].ID, AltText: "test"}},
	})
	if err != nil {
		t.Fatalf("create post: %v", err)
	}

	// Customer needs a complete session.
	if _, err := e.s.RecordConsent(ctx, customer, "tos", "2026-07"); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.RecordConsent(ctx, customer, "privacy", "2026-07"); err != nil {
		t.Fatal(err)
	}
	sess, err := e.s.CreateManualSession(ctx, customer, []service.ManualInput{{Name: "bust", ValueCM: 92}}, "")
	if err != nil {
		t.Fatalf("create session: %v", err)
	}

	delivery := &model.Delivery{RecipientName: "Cust", Phone: "+1", Line1: "1 St", City: "City", State: "State", Country: "US"}
	budget := int64(500)
	in := service.RequestInput{SessionID: sess.ID, Notes: "test", BudgetCents: &budget, Delivery: delivery}
	if _, err := e.s.CreateRequest(ctx, customer, post.ID, in); err != nil {
		t.Fatalf("create request: %v", err)
	}

	// Account deletion must be rejected with account_has_active_orders.
	var apiErr *service.Error
	if _, err := e.s.RequestDeletion(ctx, customer); !errors.As(err, &apiErr) || apiErr.Code != "account_has_active_orders" || apiErr.Status != http.StatusConflict {
		t.Fatalf("request deletion = %v, want 409 account_has_active_orders", err)
	}
}

// TestSnapshotInvalid verifies that creating a request with a deleted session
// returns 422 snapshot_invalid.
func TestSnapshotInvalid(t *testing.T) {
	e := setup(t)
	ctx := context.Background()

	customer := e.signIn(t, "uid-snap", "snap@example.com")
	designer := e.signIn(t, "uid-des2", "des2@example.com")
	if _, err := e.s.EnableDesigner(ctx, designer, "Des2", ""); err != nil {
		t.Fatal(err)
	}
	designer = e.refresh(t, designer)

	pa, err := e.s.SubmitPayoutAccount(ctx, designer, "058", "0123456789")
	if err != nil || pa.KYCState != "pending" {
		t.Fatalf("payout account: %v %+v", err, pa)
	}
	recip := e.outbox(t, kafka.EventPayoutsRecipient)
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{
		"outcome_id": uuid.NewString(), "kind": "recipient_verified",
		"designer_id": recip[0]["designer_id"], "attempt_id": recip[0]["attempt_id"],
		"recipient": map[string]string{"recipient_code": "RCP_test", "account_name": "DES2 DESIGNS", "bank_name": "GTBank", "last4": "6789"},
	}, e.s.OnPaymentOutcome)

	// Create a post with media (required for CreatePost).
	batch, err := e.s.StartPostMedia(ctx, designer, 1)
	if err != nil {
		t.Fatalf("start post media: %v", err)
	}
	mediaKey := "apparule/test/tmp/post_media/b/2/0.jpg"
	e.store.objects[mediaKey] = []byte("img")
	e.deliver(t, kafka.EventMediaUploaded, map[string]any{
		"ticket_id":  claimsOf(t, batch.Upload.Ticket).JTI,
		"account_id": designer.AccountID,
		"target":     map[string]string{"kind": "post_media", "id": batch.ID},
		"images":     []any{image(mediaKey)},
	}, e.s.OnMediaUploaded)
	got, err := e.s.MediaBatch(ctx, designer, batch.ID)
	if err != nil || len(got.Items) != 1 {
		t.Fatalf("media batch: %v %+v", err, got)
	}

	post, err := e.s.CreatePost(ctx, designer, service.PostInput{
		Caption:        "Test outfit 2",
		BasePriceCents: pricePtr(1000),
		Media: []struct {
			MediaID string `json:"media_id"`
			URL     string `json:"url"`
			AltText string `json:"alt_text"`
		}{{MediaID: got.Items[0].ID, URL: "/api/v1/media/" + got.Items[0].ID, AltText: "test"}},
	})
	if err != nil {
		t.Fatalf("create post: %v", err)
	}

	if _, err := e.s.RecordConsent(ctx, customer, "tos", "2026-07"); err != nil {
		t.Fatal(err)
	}
	if _, err := e.s.RecordConsent(ctx, customer, "privacy", "2026-07"); err != nil {
		t.Fatal(err)
	}
	sess, err := e.s.CreateManualSession(ctx, customer, []service.ManualInput{{Name: "bust", ValueCM: 92}}, "")
	if err != nil {
		t.Fatalf("create session: %v", err)
	}

	// Delete the session.
	if err := e.s.DeleteSession(ctx, customer, sess.ID); err != nil {
		t.Fatalf("delete session: %v", err)
	}

	// Request with deleted session must fail with snapshot_invalid.
	delivery := &model.Delivery{RecipientName: "Snap", Phone: "+1", Line1: "1 St", City: "City", State: "State", Country: "US"}
	var apiErr *service.Error
	in := service.RequestInput{SessionID: sess.ID, Notes: "test", Delivery: delivery}
	if _, err := e.s.CreateRequest(ctx, customer, post.ID, in); !errors.As(err, &apiErr) || apiErr.Code != "snapshot_invalid" || apiErr.Status != http.StatusUnprocessableEntity {
		t.Fatalf("create request with deleted session = %v, want 422 snapshot_invalid", err)
	}
}

// TestNameTaken verifies that renaming to an already-taken username returns
// 409 name_taken.
func TestNameTaken(t *testing.T) {
	e := setup(t)
	ctx := context.Background()

	a := e.signIn(t, "uid-a-name", "a-name@example.com")
	b := e.signIn(t, "uid-b-name", "b-name@example.com")

	// Rename b to "bob" first.
	bob := "bob"
	if _, err := e.s.UpdateMe(ctx, b, service.MePatch{Username: &bob}); err != nil {
		t.Fatalf("rename b: %v", err)
	}

	// Rename a to "bob" must fail with name_taken.
	var apiErr *service.Error
	if _, err := e.s.UpdateMe(ctx, a, service.MePatch{Username: &bob}); !errors.As(err, &apiErr) || apiErr.Code != "name_taken" || apiErr.Status != http.StatusConflict {
		t.Fatalf("rename a to bob = %v, want 409 name_taken", err)
	}
}

// TestRenameTooSoon verifies that renaming within the 30-day window returns
// 409 rename_too_soon.
func TestRenameTooSoon(t *testing.T) {
	e := setup(t)
	ctx := context.Background()

	a := e.signIn(t, "uid-a-rename", "a-rename@example.com")

	// First rename succeeds.
	first := "firstname"
	if _, err := e.s.UpdateMe(ctx, a, service.MePatch{Username: &first}); err != nil {
		t.Fatalf("first rename: %v", err)
	}

	// Immediate second rename must fail with rename_too_soon.
	var apiErr *service.Error
	second := "secondname"
	if _, err := e.s.UpdateMe(ctx, a, service.MePatch{Username: &second}); !errors.As(err, &apiErr) || apiErr.Code != "rename_too_soon" || apiErr.Status != http.StatusConflict {
		t.Fatalf("second rename = %v, want 409 rename_too_soon", err)
	}
}

// TestCreateSessionRejectsInvalidJSON verifies that a real handler endpoint
// returns 422 validation_failed for a malformed JSON body.
func TestCreateSessionRejectsInvalidJSON(t *testing.T) {
	e := setup(t)

	p := e.signIn(t, "uid-validation", "validation@example.com")
	h := &handler.Handlers{S: e.s}

	req := httptest.NewRequest(http.MethodPost, "/api/v1/me/sessions", strings.NewReader("not valid json{{"))
	req.Header.Set("Content-Type", "application/json")
	req = req.WithContext(middleware.WithPrincipal(req.Context(), p))
	rec := httptest.NewRecorder()
	h.CreateSession(rec, req)

	if rec.Code != http.StatusUnprocessableEntity {
		t.Fatalf("status = %d, want %d", rec.Code, http.StatusUnprocessableEntity)
	}
	var body map[string]any
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatalf("response body is not JSON: %v", err)
	}
	errObj, ok := body["error"].(map[string]any)
	if !ok {
		t.Fatalf("response body has no error object: %v", body)
	}
	if got := errObj["code"]; got != "validation_failed" {
		t.Fatalf("code = %q, want validation_failed", got)
	}
}

func pricePtr(v int64) *int64 { return &v }
